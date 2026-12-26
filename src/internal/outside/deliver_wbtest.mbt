///|
/// The other side: what it was asked, and what it says.
priv struct Other {
  /// The attempt and the content, one line for each time something was sent to it.
  sent : Array[String]
  keys : Array[String]
  looked_up : Array[String]
  /// What it does with the next thing it is sent, and the next time it is asked. Nothing is known of
  /// it where there is nothing here.
  replies : Array[@code.Reply]
  answers : Array[@code.Reply]
  mut held : (async () -> Unit)?
}

///|
suberror Down

///|
fn Other::new(replies~ : Array[@code.Reply] = []) -> Other {
  { sent: [], keys: [], looked_up: [], replies, answers: [], held: None, }
}

///|
fn Other::handler(self : Other, look_up~ : Bool = true) -> @code.Handler {
  {
    process: "Collect",
    send: async fn(it) {
      self.sent.push("\{it.attempt} \{@text.json_text(it.content)}")
      if !self.keys.contains(it.key) {
        self.keys.push(it.key)
      }
      if self.held is Some(f) {
        self.held = None
        f()
      }
      if self.replies.is_empty() {
        raise Down
      }
      self.replies.remove(0)
    },
    look_up: if look_up {
      Some(key => {
        self.looked_up.push(key)
        if self.answers.is_empty() {
          raise Down
        }
        self.answers.remove(0)
      })
    } else {
      None
    },
  }
}

///|
fn Bench::sender(
  self : Bench,
  other : Other,
  name~ : String = "one",
  hold~ : Hold = Hold::none(),
  look_up~ : Bool = true,
  longest~ : Int32 = 10_000,
) -> Sender raise {
  Sender::new(self.process(hold~), name, [other.handler(look_up~)], longest~)
}

///|
/// A bill that is to be collected, as a dispatch leaves it.
async fn Bench::bill(self : Bench, id : String) -> Unit {
  for
    sql in [
      ..rows_of(id),
      "INSERT INTO \"_Request_\" (\"process\", \"host_entity\", \"host_id\", \"entry\", \"event\", \"content\", \"shape\", \"step\", \"tries\", \"next_at\", \"fence\") VALUES ('Collect', 'Bill', '\{id}', 1, 'e', '{\"amount\":5}', '\{sent_shape}', 'to_send', 0, \{self.now}, 0)",
    ] {
    ignore(self.driver.execute(sql, []))
  }
}

///|
/// The state of the bill, and what has become of the request.
async fn Bench::stands(self : Bench, id : String) -> String {
  let rows = self.driver.query(
    "SELECT b.\"state\", r.\"step\" FROM \"Bill\" b JOIN \"_Request_\" r ON r.\"host_id\" = b.\"id\" WHERE b.\"id\" = '\{id}'",
    [],
  )
  guard rows is [row] &&
    row.get_at(0) is Some(Text(state)) &&
    row.get_at(1) is Some(Text(step)) else {
    fail("no such bill")
  }
  "\{state}, \{step}"
}

///|
async fn Sender::once(self : Sender) -> Int32 {
  self.deliver_round(@run.Halt::new()).did
}

///|
async fn Bench::run(self : Bench, sql : String) -> Unit {
  ignore(self.driver.execute(sql, []))
}

///|
async test "a request is sent, and its answer is done" {
  on_both("sent", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other)
    bench.bill("n1")
    let seen = Ref("")
    // By the time it is sent it is on record that it is.
    other.held = Some(async fn() { seen.val = bench.stands("n1") })
    assert_eq(one.once(), 1)
    assert_eq(seen.val, "Asking, asked")
    assert_eq(other.sent, [
      "1 {\"amount\":5,\"payer\":\"Ann\",\"title\":\"Acme\"}",
    ])
    assert_eq(other.keys, [
      request_key("Collect", { entity: "Bill", id: "n1", }),
    ])
    assert_eq(bench.stands("n1"), "Held, answered")
    bench.now += 3_600_000L
    assert_eq(one.deliver_round(@run.Halt::new()), {
      did: 0,
      more: false,
      next_at: None,
    })
  })
}

///|
async test "what nobody knows of is sent again under its key, then looked up by it" {
  on_both("retry", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    // Three attempts within ten minutes.
    bench.now += 199_999L
    assert_eq(one.once(), 0)
    bench.now += 1L
    // What was kept with the request stays, what is read anew does not.
    bench.run("UPDATE \"Bill\" SET \"amount\" = 9")
    bench.run("UPDATE \"Firm\" SET \"title\" = 'Apex'")
    assert_eq(one.once(), 1)
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq(other.sent, [
      "1 {\"amount\":5,\"payer\":\"Ann\",\"title\":\"Acme\"}", "2 {\"amount\":5,\"payer\":\"Ann\",\"title\":\"Apex\"}",
      "3 {\"amount\":5,\"payer\":\"Ann\",\"title\":\"Apex\"}",
    ])
    assert_eq(other.keys.length(), 1)
    // The last has failed: nothing more is waited for.
    assert_eq(bench.stands("n1"), "Asking, asked")
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, asked")
    assert_eq(other.looked_up, [])
    for _ in 0..<5 {
      bench.now += 60_000L
      assert_eq(one.once(), 1)
    }
    assert_eq(other.looked_up, Array::make(5, other.keys[0]))
    other.answers.push(Completed(receipt))
    bench.now += 60_000L
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(other.sent.length(), 3)
  })
}

///|
async test "what the other side has accepted is not sent again, only asked for" {
  on_both("accepted", async fn(bench) {
    let other = Other::new(replies=[Accepted])
    let one = bench.sender(other)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Asking, accepted")
    bench.now += 59_999L
    assert_eq(one.once(), 0)
    bench.now += 1L
    other.answers.push(Accepted)
    for _ in 0..<9 {
      assert_eq(one.once(), 1)
      bench.now += 60_000L
    }
    assert_eq(bench.stands("n1"), "Asking, accepted")
    // Its time is over.
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, accepted")
    assert_eq((other.sent.length(), other.looked_up.length()), (1, 9))
  })
}

///|
async test "nobody is asked where the process says so" {
  on_never("never", async fn(bench) {
    let other = Other::new(replies=[Accepted])
    let one = bench.sender(other, look_up=false)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    let round = one.deliver_round(@run.Halt::new())
    assert_eq(round, { did: 1, more: false, next_at: Some(601_000L), })
    bench.now = 601_000L
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, left")
    // The other side may still tell it by itself.
    assert_eq(
      told(one.desk.receive(answered("n1", Completed(receipt)))),
      "done",
    )
    assert_eq(bench.stands("n1"), "Held, left")
  })
}

///|
async test "a row that has gone on is not sent any more" {
  on_both("gone_on", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    bench.bill("n1")
    bench.bill("n2")
    bench.run("UPDATE \"Bill\" SET \"state\" = 'Off' WHERE \"id\" = 'n1'")
    bench.run("DELETE FROM \"Bill\" WHERE \"id\" = 'n2'")
    assert_eq(one.once(), 2)
    assert_eq(other.sent, [])
    assert_eq(bench.stands("n1"), "Off, left")
    bench.now += 3_600_000L
    assert_eq(one.once(), 0)
  })
}

///|
async test "a request with something erased in it has failed, unless it was sent" {
  on_both("erased", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    bench.bill("n1")
    bench.bill("n2")
    bench.run("UPDATE \"Bill\" SET \"payer\" = NULL WHERE \"id\" = 'n1'")
    assert_eq(one.once(), 2)
    assert_eq(bench.did, ["n1 failed content_erased"])
    assert_eq(bench.stands("n1"), "Off, answered")
    assert_eq(other.sent.length(), 1)
    // The other may have arrived: it is only asked for.
    bench.run("UPDATE \"Bill\" SET \"payer\" = NULL WHERE \"id\" = 'n2'")
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq((other.sent.length(), other.looked_up.length()), (1, 1))
    assert_eq(bench.stands("n2"), "Asking, asked")
  })
}

///|
async test "what was sent, is erased and is never asked for is left to somebody" {
  on_never("erased_never", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other, look_up=false)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    bench.run("UPDATE \"Bill\" SET \"payer\" = NULL")
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq(other.sent.length(), 1)
    assert_eq(left(one.desk), [("Collect", "content_erased")])
    assert_eq(bench.stands("n1"), "Asking, left")
  })
}

///|
async test "a request put down as something else is not sent" {
  on_both("request_otherwise", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    let older = async fn() {
      bench.run(
        "UPDATE \"_Request_\" SET \"shape\" = REPLACE(\"shape\", 'whole number', 'number with 2 digits after the point')",
      )
    }
    bench.bill("n1")
    older()
    bench.bill("n2")
    assert_eq(one.once(), 2)
    // Nobody says for the other side that it has failed.
    assert_eq(bench.did, [])
    assert_eq(bench.stands("n1"), "Asking, left")
    assert_eq(other.sent.length(), 1)
    assert_eq(left(one.desk), [("Collect", "content_otherwise: amount")])
    // Once more it cannot be told either, until the version is there that had put it down.
    let wish = async fn() {
      one.desk.try_again(clerk, one.desk.leftovers(clerk)[0].id)
    }
    assert_eq(told(wish()), "waiting")
    assert_eq(one.once(), 1)
    assert_eq(left(one.desk), [("Collect", "content_otherwise: amount")])
    bench.run("UPDATE \"_Request_\" SET \"shape\" = '\{sent_shape}'")
    assert_eq(told(wish()), "waiting")
    assert_eq(left(one.desk), [])
    other.replies.push(Completed(receipt))
    assert_eq(one.once(), 1)
    assert_eq(bench.did, ["n1 completed"])
    // The other may have arrived: it is only asked for.
    older()
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq((other.sent.length(), other.looked_up.length()), (2, 1))
  })
}

///|
async test "a secret that is not there any more is left to somebody, and one that may be absent is sent so" {
  on_both("no_secret", async fn(bench) {
    let sends = async fn(ty : @plan.TypePlan, id : String) {
      let program = {
        ..bench.program,
        processes: bench.program.processes.map(p => {
          ..p,
          sends: [
            ..p.sends,
            {
              name: "pin",
              ty,
              value: Lit(NoValue),
              anew: Some("it is never written down"),
            },
          ],
        }),
      }
      let other = Other::new()
      let one = { ..bench, program, }.sender(other)
      bench.bill(id)
      assert_eq(one.once(), 1)
      other.sent
    }
    assert_eq(sends(Secret(Text(1, 9)), "n1"), [])
    assert_eq(left(bench.process()), [("Collect", "content_missing")])
    assert_eq(bench.stands("n1"), "Asking, left")
    let sent = sends(Opt(Secret(Text(1, 9))), "n2")
    assert_eq(sent.length(), 1)
    assert_true(sent[0].contains("\"pin\":null"))
  })
}

///|
async test "a row that cannot go where nothing is known is told, and tried again" {
  on_both("unknown_undone", async fn(bench) {
    let other = Other::new(replies=[Accepted])
    let one = bench.sender(other)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    bench.now += 600_000L
    bench.ways["n1 unknown"] = Says("too_many")
    assert_eq(one.once(), 1)
    assert_eq(left(one.desk), [("Collect", "unknown_undone")])
    assert_eq(one.once(), 0)
    bench.now += 60_000L
    bench.ways.clear()
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, accepted")
    assert_eq(left(one.desk), [])
  })
}

///|
/// The process ends while the other side has the request.
async fn Sender::ends_in_it(self : Sender, other : Other) -> Unit {
  let there = Ref(false)
  other.held = Some(async fn() {
    there.val = true
    @async.sleep(60_000)
  })
  @async.with_task_group(async fn(group) {
    let task = group.spawn(() => self.once(), allow_failure=true)
    while !there.val && task.try_wait() is None {
      @async.sleep(5)
    }
    task.cancel()
  })
}

///|
async test "when a process ends, another sends it once the time it was taken for is over" {
  on_both("lease", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other)
    let two = bench.sender(other, name="two")
    bench.bill("n1")
    one.ends_in_it(other)
    // It cannot be given back: it may have arrived.
    assert_eq(one.give_back(), 0)
    bench.now += 59_999L
    let round = two.deliver_round(@run.Halt::new())
    assert_eq(round, { did: 0, more: false, next_at: Some(61_000L), })
    bench.now += 1L
    assert_eq(two.once(), 1)
    assert_eq(other.sent.map(s => s[:1].to_owned()), ["1", "2"])
    assert_eq(other.keys.length(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
async test "a request that ends the process as often as it may be sent is not sent again" {
  on_never("sent_ends", async fn(bench) {
    let other = Other::new()
    bench.bill("n1")
    for _ in 0..<3 {
      bench.sender(other, look_up=false).ends_in_it(other)
      bench.now += 60_000L
    }
    assert_eq(other.sent.map(s => s[:1].to_owned()), ["1", "2", "3"])
    // Nobody knows what has become of it, and that is what the row says.
    let one = bench.sender(other, look_up=false)
    for _ in 0..<2 {
      ignore(one.once())
      bench.now += 600_000L
    }
    assert_eq(other.sent.length(), 3)
    assert_eq(bench.stands("n1"), "Unclear, left")
  })
}

///|
async test "who has lost a request writes nothing about it, but what he was answered counts" {
  on_both("fence", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    let two = bench.sender(other)
    bench.bill("n1")
    let holder = async fn() {
      let rows = bench.driver.query(
        "SELECT \"holder\", \"next_at\" FROM \"_Request_\" WHERE \"host_id\" = 'n1'",
        [],
      )
      @debug.to_string((rows[0].get_at(0), rows[0].get_at(1)))
    }
    let seen : Array[String] = []
    // The first is slow; meanwhile the second takes it over and is not done either.
    other.held = Some(async fn() {
      bench.now += 60_000L
      other.held = Some(async fn() {
        seen.push(holder())
        // The first comes back with nothing while the second is at it.
        one.desk.put_back(
          {
            process: "Collect",
            host: { entity: "Bill", id: "n1", },
            fence: 1L,
          },
          0L,
          None,
        )
        seen.push(holder())
        other.replies.push(Completed(receipt))
      })
      assert_eq(two.once(), 1)
      other.replies.push(Completed(receipt))
    })
    assert_eq(one.once(), 1)
    assert_eq(seen.length(), 2)
    assert_eq(seen[0], seen[1])
    assert_eq(bench.did, ["n1 completed"])
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
async test "that the other side has it lets go of no request somebody else has in hand" {
  on_both("late_accepted", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other, name="one")
    let two = bench.sender(other, name="two")
    let three = bench.sender(other, name="three")
    bench.bill("n1")
    let holder = async fn() {
      let rows = bench.driver.query(
        "SELECT \"holder\" FROM \"_Request_\" WHERE \"host_id\" = 'n1'",
        [],
      )
      rows[0].get_at(0)
    }
    let seen = []
    // The first is slow, and the second has taken it over when the first hears that they have it.
    other.held = Some(async fn() {
      bench.now += 60_000L
      other.held = Some(async fn() {
        guard bench.program.process("Collect") is Some(process) else {
          fail("the process")
        }
        let host : @plan.RowKey = { entity: "Bill", id: "n1", }
        let first : Lease = { process: "Collect", host, fence: 1L, }
        one.desk.accepted(process, host, Some(first))
        seen.push(holder())
        assert_eq(told(one.desk.receive(answered("n1", Accepted))), "done")
        seen.push(holder())
        // Nobody else takes it while the second is at it.
        bench.now += 1_000L
        assert_eq(three.once(), 0)
        other.replies.push(Accepted)
      })
      assert_eq(two.once(), 1)
      seen.push(holder())
      other.replies.push(Accepted)
    })
    assert_eq(one.once(), 1)
    assert_eq(seen, [Some(Text("two")), Some(Text("two")), Some(Null)])
    assert_eq(other.sent.length(), 2)
    assert_eq(bench.stands("n1"), "Asking, accepted")
  })
}

///|
async test "what was taken and not sent is given back" {
  on_both("give_back", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other)
    let two = bench.sender(other, name="two")
    bench.bill("n1")
    for lease in one.take() {
      one.idle[lease.key()] = lease
    }
    assert_eq(two.once(), 0)
    assert_eq(one.give_back(), 1)
    assert_eq(one.give_back(), 0)
    assert_eq(two.once(), 1)
    assert_eq(other.sent.map(s => s[:1].to_owned()), ["1"])
  })
}

///|
async test "of several that were taken those are given back that are still in the same hand" {
  on_both("give_back_several", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    let two = bench.sender(other, name="two")
    for id in ["n1", "n2", "n3"] {
      bench.bill(id)
    }
    for lease in one.take() {
      one.idle[lease.key()] = lease
    }
    // His time is over for the second, and another has it now.
    bench.run("UPDATE \"_Request_\" SET \"until\" = 0 WHERE \"host_id\" = 'n2'")
    assert_eq(two.take().map(lease => lease.host.id), ["n2"])
    assert_eq(one.give_back(), 2)
    let held = bench.driver.query(
      "SELECT \"host_id\", \"holder\" FROM \"_Request_\" WHERE \"holder\" IS NOT NULL",
      [],
    )
    assert_eq(held.map(row => (row.get_at(0), row.get_at(1))), [
      (Some(Text("n2")), Some(Text("two"))),
    ])
  })
}

///|
async test "to give back many takes no more than to give back one" {
  on_both("give_back_many", async fn(bench) {
    let kept = Kept::{ inner: bench.driver, said: [], open: Map([]), }
    let desk : Desk = { ..bench.process(), driver: kept, }
    let sender = Sender::new(
      desk,
      "one",
      [Other::new().handler()],
      longest=10_000,
    )
    let took = []
    // No more than so many are taken at once.
    for many in [1, 2, AtOnce] {
      for i in 0..<many {
        bench.bill("n\{many}_\{i}")
      }
      for lease in sender.take() {
        sender.idle[lease.key()] = lease
      }
      kept.said.clear()
      assert_eq(sender.give_back(), many)
      took.push(kept.said.length())
      bench.run("DELETE FROM \"_Request_\"")
    }
    assert_true(took[0] > 0)
    assert_eq(took, [took[0], took[0], took[0]])
  })
}

///|
async test "an answer that comes by itself ends the sending" {
  on_both("by_itself", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    bench.bill("n1")
    bench.bill("n2")
    assert_eq(one.once(), 2)
    bench.ways["n1 completed"] = Breaks
    assert_eq(
      told(one.desk.receive(answered("n1", Completed(receipt)))),
      "waiting",
    )
    assert_eq(told(one.desk.receive(answered("n2", Accepted))), "done")
    assert_eq(bench.stands("n1"), "Asking, answered")
    assert_eq(bench.stands("n2"), "Asking, accepted")
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq((other.sent.length(), other.looked_up.length()), (2, 1))
  })
}

///|
async test "an attempt that takes too long is one of which nothing is known" {
  on_both("too_long", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other, longest=20)
    bench.bill("n1")
    other.held = Some(async fn() { @async.sleep(60_000) })
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Asking, asked")
    bench.now += 200_000L
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
async test "an older version sends nothing" {
  on_both("older_sender", async fn(bench) {
    let other = Other::new()
    let one = bench.sender(other)
    bench.bill("n1")
    bench.older(true)
    let mut outdated = false
    let _ = one.once() catch {
      @run.Stop::Outdated => {
        outdated = true
        0
      }
      err => raise err
    }
    assert_true(outdated)
    assert_eq(other.sent, [])
    assert_eq(bench.stands("n1"), "Asking, to_send")
  })
}

///|
async test "an answer that is not as declared is none, and somebody is told" {
  on_both("bad_answer", async fn(bench) {
    let other = Other::new(replies=[
      Completed({}),
      Completed(receipt_with("more", Int(1L))),
      Completed(receipt_with("receipt", Int(1L))),
    ])
    let one = bench.sender(other)
    bench.bill("n1")
    for _ in 0..<3 {
      assert_eq(one.once(), 1)
      assert_eq(bench.stands("n1"), "Asking, asked")
      bench.now += 200_000L
    }
    assert_eq(left(one.desk), [("Collect", "bad_answer")])
    // It comes to an end like any other of which nothing is known.
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, asked")
    other.answers.push(Completed(receipt_with("receipt", Text("a\u{0}b"))))
    bench.now += 60_000L
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Unclear, asked")
    assert_eq(bench.did, [])
  })
}

///|
async test "whatever words the other side fails with, it has failed" {
  on_both("words", async fn(bench) {
    let bad = "no\u{0}" + "\u{1F600}"[:1].to_owned() + "x".repeat(5000)
    let other = Other::new(replies=[Failed(code=bad, message=bad)])
    let one = bench.sender(other)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Off, answered")
    assert_eq(bench.did.length(), 1)
    assert_true(bench.did[0].has_prefix("n1 failed no"))
    assert_true(bench.did[0].length() < 120)
  })
}

///|
async test "what is done about one request leaves the others as they are" {
  on_both("others", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other)
    bench.bill("n1")
    bench.bill("n2")
    let of_two = async fn() {
      let rows = bench.driver.query(
        "SELECT \"step\", \"tries\", \"next_at\", \"holder\", \"until\", \"fence\", \"fault\" FROM \"_Request_\" WHERE \"host_id\" = 'n2'",
        [],
      )
      (0).until(7).map(i => @debug.to_string(rows[0].get_at(i))).join(" ")
    }
    let leases = one.take()
    guard leases.iter().find_first(l => l.host.id == "n1") is Some(first) else {
      fail("not taken")
    }
    let before = of_two()
    one.deliver(first)
    assert_eq(bench.stands("n1"), "Held, answered")
    one.idle["n1"] = first
    let _ = one.give_back()
    one.desk.put_back(first, 5L, Some("x"))
    one.desk.left(first)
    assert_eq(of_two(), before)
  })
}

///|
async test "a request for which there was no connection was not tried" {
  on_both("busy", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let hold = Hold::none()
    let one = bench.sender(other, hold~)
    bench.bill("n1")
    hold.busy = true
    for _ in 0..<5 {
      let did = one.once() catch { _ => 0 }
      assert_eq(did, 0)
      bench.now += 60_000L
    }
    hold.busy = false
    assert_eq(one.once(), 1)
    assert_eq(other.sent.map(s => s[:1].to_owned()), ["1"])
  })
}

///|
async test "what nobody sends is told after an hour" {
  on_both("not_sent", async fn(bench) {
    bench.bill("n1")
    let desk = bench.process()
    bench.now += 3_599_999L
    assert_eq(left(desk), [])
    bench.now += 1L
    assert_eq(left(desk), [("Collect", "not_sent")])
  })
}

///|
test "no two requests have one key" {
  let key = request_key
  assert_not_eq(
    key("pay", { entity: "Order", id: "1", }),
    key("pay.5.Order", { entity: "", id: "1", }),
  )
  assert_not_eq(
    key("pay", { entity: "Order", id: "1", }),
    key("pay", { entity: "Offer", id: "1", }),
  )
  assert_not_eq(
    key("pay", { entity: "a", id: "1.1.b", }),
    key("pay", { entity: "a.1", id: "1.b", }),
  )
}

///|
async test "every process has its handler, and no other" {
  let bench = Bench::new(@driver.SqliteDriver::open_memory())
  let handler = Other::new().handler()
  let wrong = [
    [],
    [handler, handler],
    [handler, { ..handler, process: "Nobody", }],
    [{ ..handler, look_up: None, }],
  ]
  let mut refused = 0
  for handlers in wrong {
    let _ = Sender::new(bench.process(), "one", handlers, longest=10) catch {
      Broken(_) => {
        refused += 1
        continue
      }
      err => raise err
    }
  }
  assert_eq(refused, 4)
}

///|
async test "postgres: two that take at once do not get the same" {
  on_postgres("take", async fn(bench) {
    let hold = Hold::none()
    let other = Other::new()
    let one = bench.sender(other, hold~)
    let two = bench.sender(other, name="two")
    for i in 0..<10 {
      bench.bill("n\{i}")
    }
    let second : Array[Lease] = []
    hold.kept = Some(async fn() {
      // It does not wait for the first either.
      second.append(@async.with_timeout(5_000, () => two.take()))
    })
    let first = one.take()
    assert_eq((first.length(), second.length()), (8, 2))
    assert_true(second.all(l => !first.iter().any(o => o.host == l.host)))
    assert_true(one.take().is_empty() && two.take().is_empty())
  })
}

///|
async test "what is answered after it was taken and before it is sent is not sent, whoever hears of it" {
  on_both("in_hand", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = bench.sender(other)
    bench.bill("n1")
    bench.bill("n2")
    let taken = one.take()
    assert_eq(taken.length(), 2)
    // Another process finds nothing left to be taken, and hears an answer.
    let two = bench.sender(other, name="two")
    assert_eq(two.once(), 0)
    assert_eq(
      told(two.desk.receive(answered("n1", Completed(receipt)))),
      "done",
    )
    for lease in taken {
      one.deliver(lease)
    }
    assert_eq(other.keys, [
      request_key("Collect", { entity: "Bill", id: "n2", }),
    ])
    assert_eq(other.sent.length(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(bench.stands("n2"), "Held, answered")
    assert_eq(bench.lines(), 2L)
  })
}

///|
test "what is sent keeps every digit" {
  let sent = (ty : @plan.TypePlan, value : @plan.Value) => {
    @text.json_text(outgoing(ty, value))
  }
  assert_eq(sent(Decimal(18, 2), Int(1250L)), "\"12.50\"")
  assert_eq(sent(Decimal(18, 2), Int(-5L)), "\"-0.05\"")
  assert_eq(sent(Decimal(18, 0), Int(7L)), "\"7\"")
  assert_eq(sent(Int, Int(9007199254740993L)), "9007199254740993")
  assert_eq(sent(Opt(Decimal(5, 3)), Null), "null")
  assert_eq(sent(Json, Text("{\"a\":[1]}")), "{\"a\":[1]}")
  assert_eq(
    sent(
      List(
        Record({
          who: who(Anyone, "anyone"),
          items: [item("price", Decimal(9, 1)), item("note", Opt(Text(0, 9)))],
          checks: [],
          unfit: [],
        }),
      ),
      Many([One({ "price": Int(15L) })]),
    ),
    "[{\"price\":\"1.5\",\"note\":null}]",
  )
}

///|
async test "what a handler raises is not written down, only that it did" {
  on_both("raises", async fn(bench) {
    let other = Other::new()
    let handler = {
      ..other.handler(),
      send: _ => raise Failure("password of Ann"),
    }
    let one = Sender::new(bench.process(), "one", [handler], longest=10_000)
    bench.bill("n1")
    assert_eq(one.once(), 1)
    let rows = bench.driver.query(
      "SELECT \"fault\" FROM \"_Request_\" WHERE \"host_id\" = 'n1'",
      [],
    )
    guard rows[0].get_at(0) is Some(Text(fault)) else { fail("no fault") }
    assert_true(fault.contains("the handler of Collect"))
    assert_true(!fault.contains("Ann") && !fault.contains("password"))
  })
}

///|
async test "handlers taken away later are still there" {
  on_both("handlers", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt)])
    let handlers = [other.handler()]
    let one = Sender::new(bench.process(), "one", handlers, longest=10_000)
    handlers.clear()
    bench.bill("n1")
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
test "an answer with JSON in it that cannot be read is none" {
  assert_true(is_of(Json, Text("{\"a\":[1]}")))
  assert_true(!is_of(Json, Text("{\"a\":")))
  assert_true(!is_of(Json, Text("[".repeat(100_000) + "]".repeat(100_000))))
}

///|
async test "one request that goes wrong holds no other up, and is told" {
  on_both("one_wrong", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt), Completed(receipt)])
    let one = bench.sender(other)
    for id in ["n1", "n2", "n3"] {
      bench.bill(id)
    }
    bench.run(
      "UPDATE \"_Request_\" SET \"content\" = '[]' WHERE \"host_id\" = 'n2'",
    )
    assert_eq(one.once(), 2)
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(bench.stands("n3"), "Held, answered")
    let mut told = 0
    for _ in 0..<2 {
      let _ = one.once() catch {
        @run.Stop::Broken(_) => {
          told += 1
          0
        }
        err => raise err
      }
    }
    assert_eq(told, 1)
  })
}

///|
async test "an answer that cannot be written down is asked for again under the same key" {
  on_both("not_kept", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt), Completed(receipt)])
    let hold = Hold::none()
    let one = bench.sender(other, hold~)
    bench.bill("n1")
    // It has done it; then there is no connection.
    other.held = Some(() => hold.busy = true)
    let _ = one.once() catch { _ => 0 }
    assert_eq(other.sent.length(), 1)
    hold.busy = false
    assert_eq(bench.did, [])
    for _ in 0..<3 {
      bench.now += 60_000L
      let _ = one.once()
    }
    // It was sent once more, as the second attempt, and is one thing for the other side.
    assert_eq(other.sent.map(s => s[:1].to_owned()), ["1", "2"])
    assert_eq(other.keys.length(), 1)
    assert_eq(bench.did, ["n1 completed"])
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
async test "whoever is stopped before any of his transactions, or right before its end, leaves it to the next" {
  on_both("stopped", async fn(bench) {
    let mut at = 0
    let mut more = true
    // Each time one transaction later, until nothing is left where he could be stopped.
    while more {
      at += 1
      for ends in [false, true] {
        let id = "n\{at}\{ends}"
        let other = Other::new(replies=[Completed(receipt), Completed(receipt)])
        let hold = Hold::none()
        let one = bench.sender(other, hold~)
        bench.bill(id)
        let there = Ref(false)
        let stand = async fn() {
          there.val = true
          @async.sleep(60_000)
        }
        fn wait(left : Int32) -> (async () -> Unit)? {
          Some(async fn() {
            if left == 1 {
              stand()
            } else if ends {
              hold.kept = wait(left - 1)
            } else {
              hold.begins = wait(left - 1)
            }
          })
        }

        if ends {
          hold.kept = wait(at)
        } else {
          hold.begins = wait(at)
        }
        @async.with_task_group(async fn(group) {
          let task = group.spawn(() => one.once(), allow_failure=true)
          while !there.val && task.try_wait() is None {
            @async.sleep(1)
          }
          task.cancel()
        })
        more = there.val
        let next = bench.sender(other, name="next")
        for _ in 0..<3 {
          bench.now += 60_000L
          let _ = next.once()
          let _ = next.desk.received_round(Counts::new(), @run.Halt::new())
        }
        assert_eq(bench.stands(id), "Held, answered")
        assert_eq(
          bench.did.iter().filter(d => d == "\{id} completed").count(),
          1,
        )
        assert_eq(other.keys.length(), 1)
      }
    }
    assert_true(at > 3)
  })
}
