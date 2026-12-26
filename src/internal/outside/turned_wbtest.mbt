///|
let receipt : @plan.Cells = { "receipt": Text("x"), "by": Null }

///|
fn receipt_with(name : String, value : @plan.Value) -> @plan.Cells {
  let out = receipt.copy()
  out[name] = value
  out
}

///|
fn failed(code : String) -> @code.Reply {
  Failed(code~, message="No")
}

///|
/// Tells one answer after the other about the same row.
async fn Bench::hears(self : Bench, desk : Desk, reply : @code.Reply) -> String {
  self.now += 1L
  told(desk.receive(answered("b1", reply)))
}

///|
async fn Bench::round(self : Bench, desk : Desk) -> Int32 {
  let _ = self
  desk.received_round(Counts::new(), @run.Halt::new()).did
}

///|
async fn Bench::troubles(self : Bench) -> Array[String] {
  self.driver
  .query("SELECT \"kind\" FROM \"_Trouble_\" WHERE \"closed_at\" IS NULL", [])
  .map(r => if r.get_at(0) is Some(Text(s)) { s } else { "?" })
}

///|
async test "the other side takes back what it said" {
  on_both("turned", async fn(bench) {
    let desk = bench.process()
    assert_eq(bench.hears(desk, failed("no")), "done")
    // The same with another word in it is no taking back.
    assert_eq(bench.hears(desk, failed("never")), "kept_for_review")
    assert_eq(bench.hears(desk, Completed(receipt)), "done")
    // An old letter once more, or has it changed its mind again? Nobody can tell.
    assert_eq(bench.hears(desk, failed("no")), "kept_for_review")
    assert_eq(bench.hears(desk, Completed(receipt)), "done before")
    assert_eq(bench.hears(desk, failed("at last")), "done")
    assert_eq(bench.did, [
      "b1 failed no", "b1 turned completed", "b1 turned failed at last",
    ])
    // Of another row it is another thing.
    assert_eq(told(desk.receive(answered("b2", Completed(receipt)))), "done")
    let there = desk.leftovers(clerk)
    assert_eq(there.map(l => l.why), ["differs", "turned", "turned_again"])
    assert_true(
      there.all(l => {
        l.at == "Collect" && l.row == Some({ entity: "Bill", id: "b1", })
      }),
    )
    // What was done about it is done: somebody only has to know.
    for one in there {
      assert_eq(told(desk.try_again(clerk, one.id)), "already_done")
      desk.close(clerk, one.id, "seen")
    }
    assert_eq(left(desk), [])
  })
}

///|
async test "an answer that takes back one not done waits for that one" {
  on_both("unheard", async fn(bench) {
    let desk = bench.process()
    bench.ways["b1 failed no"] = Says("too_late")
    assert_eq(bench.hears(desk, failed("no")), "too_late")
    assert_eq(bench.hears(desk, Completed(receipt)), "kept_for_review")
    assert_eq(bench.did, [])
    assert_eq(left(desk), [
      ("Collect", "too_late"),
      ("Collect", "earlier_not_done"),
    ])
    let first = desk.leftovers(clerk)[0].id
    bench.ways.clear()
    assert_eq(told(desk.try_again(clerk, first)), "done")
    assert_eq(bench.round(desk), 1)
    assert_eq(bench.did, ["b1 failed no", "b1 turned completed"])
    assert_eq(left(desk), [("Collect", "turned")])
  })
}

///|
async test "an answer after one that was closed is the first" {
  on_both("closed", async fn(bench) {
    let desk = bench.process()
    bench.ways["b1 failed no"] = Says("too_late")
    assert_eq(bench.hears(desk, failed("no")), "too_late")
    assert_eq(bench.hears(desk, Completed(receipt)), "kept_for_review")
    desk.close(clerk, desk.leftovers(clerk)[0].id, "not true")
    assert_eq(bench.round(desk), 1)
    assert_eq(bench.did, ["b1 completed"])
    assert_eq(left(desk), [])
    // Said again, the closed one stays closed.
    assert_eq(bench.hears(desk, failed("no")), "already_closed")
    // Another one takes back what was done.
    assert_eq(bench.hears(desk, failed("other")), "done")
    assert_eq(bench.did, ["b1 completed", "b1 turned failed other"])
  })
}

///|
async test "taking back that cannot be done is left, and is a trouble of the row" {
  on_both("undone", async fn(bench) {
    let desk = bench.process()
    assert_eq(bench.hears(desk, failed("no")), "done")
    bench.ways["b1 turned completed"] = Says("over_the_limit")
    assert_eq(bench.hears(desk, Completed(receipt)), "over_the_limit")
    assert_eq(bench.troubles(), ["turned_undone"])
    // It is told once.
    assert_eq(left(desk), [("Collect", "over_the_limit")])
    let id = desk.leftovers(clerk)[0].id
    bench.ways.clear()
    assert_eq(told(desk.try_again(clerk, id)), "done")
    assert_eq(bench.troubles(), ["turned"])
    assert_eq(bench.did, ["b1 failed no", "b1 turned completed"])
  })
}

///|
async test "what came before something that was done is not done after it" {
  on_both("before", async fn(bench) {
    let desk = bench.process()
    bench.ways["b1 failed no"] = Says("too_late")
    assert_eq(bench.hears(desk, failed("no")), "too_late")
    assert_eq(bench.hears(desk, failed("never")), "kept_for_review")
    let there = desk.leftovers(clerk)
    bench.ways.clear()
    assert_eq(told(desk.try_again(clerk, there[1].id)), "done")
    assert_eq(bench.hears(desk, Completed(receipt)), "done")
    assert_eq(told(desk.try_again(clerk, there[0].id)), "already_done")
    assert_eq(bench.did, ["b1 failed never", "b1 turned completed"])
  })
}

///|
async test "an answer looks again when the one before it is closed under way" {
  on_postgres("looks_again", async fn(bench) {
    let desk = bench.process()
    assert_eq(bench.hears(desk, failed("no")), "done")
    let hold = Hold::none()
    let one = bench.process(hold~)
    hold.asked = Some(async fn() {
      let _ = bench.driver.execute(
        "UPDATE \"_Received_\" SET \"conclusion\" = 'closed', \"reason\" = 'x' WHERE \"cause\" = 'Failed'",
        [],
      )
    })
    assert_eq(bench.hears(one, Completed(receipt)), "done")
    assert_true(hold.asked is None)
    // It is the first answer now, and comes too late: the row does not wait for one.
    assert_eq(bench.did, ["b1 failed no"])
  })
}

///|
/// Somebody of the application moves the row by hand.
async fn Bench::moves(self : Bench, state : String) -> Unit {
  self.run("UPDATE \"Bill\" SET \"state\" = '\{state}' WHERE \"id\" = 'b1'")
}

///|
async test "what is said once more in other words goes by where the row stands now" {
  on_both("stands", async fn(bench) {
    let desk = bench.process()
    assert_eq(bench.hears(desk, failed("one")), "done")
    bench.moves("Held")
    assert_eq(bench.hears(desk, failed("two")), "done")
    assert_eq(bench.hears(desk, Completed(receipt)), "done")
    assert_eq(bench.hears(desk, failed("three")), "done")
    bench.moves("Held")
    assert_eq(bench.hears(desk, failed("four")), "done")
    assert_eq(bench.did, [
      "b1 failed one", "b1 turned failed two", "b1 turned completed", "b1 turned failed three",
      "b1 turned failed four",
    ])
    // Word for word the same is never done again, wherever the row stands.
    bench.moves("Held")
    assert_eq(bench.hears(desk, failed("four")), "done before")
    assert_eq(bench.did.length(), 5)
  })
}

///|
async test "it is done twice: another receipt is left to somebody, unless the row was taken back" {
  on_both("receipts", async fn(bench) {
    let desk = bench.process()
    let other = (text : String) => {
      @code.Reply::Completed(receipt_with("receipt", Text(text)))
    }
    assert_eq(bench.hears(desk, Completed(receipt)), "done")
    assert_eq(bench.hears(desk, other("y")), "kept_for_review")
    assert_eq(left(desk), [("Collect", "differs")])
    bench.moves("Off")
    bench.ways["b1 turned completed"] = Says("over_the_limit")
    assert_eq(bench.hears(desk, other("z")), "over_the_limit")
    // Its timers wait as long as nobody has seen to it.
    assert_eq(bench.troubles(), ["turned_undone"])
    bench.ways.clear()
    let undone = desk
      .leftovers(clerk)
      .iter()
      .find_first(l => l.why == "over_the_limit")
      .unwrap()
    assert_eq(told(desk.try_again(clerk, undone.id)), "done")
    assert_eq(bench.did, ["b1 completed", "b1 turned completed"])
    assert_eq(bench.troubles(), ["turned"])
  })
}

///|
/// The ids go down, so that whoever went by them would have the second for the first.
fn Bench::downwards(self : Bench) -> Unit {
  self.ids -= 10
}

///|
async test "of two answers of one moment the one that came first is the first" {
  on_both("one_moment", async fn(bench) {
    let desk = bench.process()
    bench.ids = 500
    assert_eq(told(desk.receive(answered("b1", failed("no")))), "done")
    bench.downwards()
    assert_eq(told(desk.receive(answered("b1", Completed(receipt)))), "done")
    bench.downwards()
    assert_eq(told(desk.receive(answered("b2", Completed(receipt)))), "done")
    bench.downwards()
    assert_eq(told(desk.receive(answered("b2", failed("no")))), "done")
    assert_eq(bench.did, [
      "b1 failed no", "b1 turned completed", "b2 completed", "b2 turned failed no",
    ])
  })
}

///|
async test "of two answers the one that came first is the first, though the clock of the one who took the second is behind" {
  on_both("clock_behind", async fn(bench) {
    let one = bench.process()
    let two = bench.process(behind=60_000L)
    assert_eq(told(one.receive(answered("b1", failed("no")))), "done")
    assert_eq(told(two.receive(answered("b1", Completed(receipt)))), "done")
    assert_eq(bench.did, ["b1 failed no", "b1 turned completed"])
  })
}

///|
async test "postgres: of two answers at once the one that is written down first is the first" {
  for behind in [0L, 60_000L] {
    on_postgres("first_written", async fn(bench) {
      let hold = Hold::none()
      let one = bench.process(hold~)
      let two = bench.process(behind~)
      bench.ids = 500
      @async.with_task_group(async fn(group) {
        hold.kept = Some(async fn() {
          hold.kept = None
          bench.downwards()
          bench.downwards()
          group.spawn_bg(async fn() {
            ignore(two.receive(answered("b1", Completed(receipt))))
          })
          // It has looked at its clock, and waits for the first to be written down.
          bench.waits(1L)
        })
        // Either of the two may do both.
        ignore(one.receive(answered("b1", failed("no"))))
      })
      assert_eq(bench.did, ["b1 failed no", "b1 turned completed"])
    })
  }
}
