///|
fn Bench::loops(
  self : Bench,
  other : Other,
  name : String,
  blobs~ : async (@run.Halt) -> @run.Round = fn(_) {
    { did: 0, more: false, next_at: None, }
  },
) -> Loops raise {
  let sender = {
    ..self.sender(other, name~),
    desk: self.process(line=Line::new()),
  }
  { desk: sender.desk, sender, counts: Counts::new(), blobs, idle: 20, }
}

///|
/// After so many milliseconds something is taken for never to come, and the test fails instead of standing
/// still for ever. It says nothing about how fast anything is: it is far longer than all of it takes on a
/// machine that is busy with other things. The clock of the desks does not go on meanwhile, so what is stuck
/// stays stuck.
const Never : Int32 = 120_000

///|
/// Waits until it is so.
async fn until(what : String, f : async () -> Bool) -> Unit {
  @async.with_timeout_opt(Never, async fn() {
    while !f() {
      @async.sleep(10)
    }
  }).unwrap_or_else(() => fail("it never came to be that \{what}"))
}

///|
async test "two processes that run at once do everything, and everything once" {
  on_both("loops", async fn(bench) {
    let halt = @run.Halt::new()
    let others = [Other::new(), Other::new()]
    for i in 0..<20 {
      bench.bill("n\{10 + i}")
    }
    for other in others {
      for _ in 0..<20 {
        other.replies.push(Completed(receipt))
      }
    }
    // Reports nobody has had time for, and timers of rows nothing is sent for.
    for i in 0..<10 {
      bench.ways["p\{i} 1"] = NoTime
      let _ = bench.process().receive(paid("p\{i}", 1L))
    }
    bench.ways.clear()
    bench.sets("b1", "reminds", 900L)
    bench.sets("b2", "lapses", 900L)
    @async.with_task_group(async fn(group) {
      for i, other in others {
        let loops = bench.loops(other, "process \{i}")
        group.spawn_bg(() => loops.run(halt))
      }
      until("all is done", () => bench.did.length() == 32)
      @async.sleep(100)
      halt.ask()
    })
    assert_eq(bench.did.length(), 32)
    assert_eq(bench.lines(), 32L)
    let sent = others.map(o => o.keys).flatten()
    assert_eq(sent.length(), 20)
    assert_eq(
      others.map(o => o.sent.length()).fold(init=0, (a, b) => a + b),
      20,
    )
    let rows = bench.driver.query(
      "SELECT count(*) FROM \"_Request_\" WHERE \"holder\" IS NOT NULL",
      [],
    )
    assert_true(rows[0].get_at(0) is Some(Int(0L)))
  })
}

///|
async test "a loop that fails is told, goes on, and holds no other up" {
  on_both("loop_failed", async fn(bench) {
    let halt = @run.Halt::new()
    let broken = Ref(true)
    let loops = bench.loops(Other::new(), "one", blobs=_ => {
      if broken.val {
        raise @run.Broken("the store is away")
      }
      { did: 0, more: false, next_at: None, }
    })
    let desk = bench.process()
    @async.with_task_group(async fn(group) {
      group.spawn_bg(() => loops.run(halt))
      until("it is told", () => left(desk) == [("blobs", "loop_failed")])
      bench.sets("b1", "lapses", 900L)
      until("the timer went off", () => bench.did.length() == 1)
      broken.val = false
      until("it is over", () => left(desk) == [])
      halt.ask()
    })
  })
}

///|
async test "a process whose version was replaced stops by itself" {
  on_both("loops_older", async fn(bench) {
    let other = Other::new()
    let loops = bench.loops(other, "one")
    bench.bill("n1")
    bench.older(true)
    let mut outdated = false
    @async.with_timeout(Never, () => loops.run(@run.Halt::new())) catch {
      @run.Stop::Outdated => outdated = true
      err => raise err
    }
    assert_true(outdated)
    assert_eq(other.sent, [])
  })
}

///|
async test "whoever is told to stop lets what was sent be answered" {
  on_both("loops_halt", async fn(bench) {
    let halt = @run.Halt::new()
    let other = Other::new(replies=[Completed(receipt)])
    let loops = bench.loops(other, "one")
    bench.bill("n1")
    other.held = Some(async fn() {
      halt.ask()
      @async.sleep(200)
    })
    @async.with_timeout(Never, () => loops.run(halt))
    assert_eq(bench.stands("n1"), "Held, answered")
  })
}

///|
async test "whoever is told to stop gives back what was taken and not sent" {
  on_both("loops_back", async fn(bench) {
    let halt = @run.Halt::new()
    let other = Other::new()
    let hold = Hold::none()
    let loops = {
      ..bench.loops(other, "one"),
      desk: bench.process(),
      sender: bench.sender(other, hold~),
    }
    bench.bill("n1")
    // It is being taken when the process is told to stop.
    hold.kept = Some(() => halt.ask())
    @async.with_timeout(Never, () => loops.run(halt))
    assert_eq(other.sent, [])
    let rows = bench.driver.query(
      "SELECT \"step\", \"holder\" FROM \"_Request_\" WHERE \"host_id\" = 'n1'",
      [],
    )
    assert_true(
      rows is [row] &&
      row.get_at(0) == Some(Text("to_send")) &&
      row.get_at(1) == Some(Null),
    )
  })
}
