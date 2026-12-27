// In one process what comes from outside is done one after the other. What waits in that line is only the
// doing, a transaction or two; and whoever waits in it gets out of it, whatever becomes of who was before.

///|
/// A process with a line, as a worker has it.
fn Bench::in_line(self : Bench, hold~ : Hold = Hold::none()) -> Desk {
  self.process(hold~, line=Line::new())
}

///|
/// While he does it, nobody else of this process has his turn.
async fn while_somebody_is_at_it(desk : Desk, f : async () -> Unit) -> Unit {
  guard desk.line is Some(line) else { fail("it has no line") }
  line.turn.acquire()
  defer line.turn.release()
  f()
}

///|
fn Desk::waiting(self : Desk) -> Int32 {
  match self.line {
    Some(line) => line.waiting.length()
    None => 0
  }
}

///|
/// That another system does not answer holds up nobody but who has asked it: reports are done, timers go off,
/// and other requests are sent and answered.
async test "a request nobody answers holds up nothing else of the process" {
  on_both("line_away", async fn(bench) {
    let other = Other::new(replies=[Completed(receipt), Completed(receipt)])
    let one = { ..bench.sender(other), desk: bench.in_line(), }
    let halt = @run.Halt::new()
    let answers = Ref(false)
    bench.bill("n1")
    other.held = Some(() => until("it answers", () => answers.val))
    @async.with_task_group(async fn(group) {
      group.spawn_bg(() => assert_eq(one.once(), 1))
      until("it is asked", () => other.sent.length() == 1)
      // A report that is told, and one that is found.
      assert_eq(told(one.desk.receive(paid("a", 5L))), "done")
      bench.ways["b 6"] = NoTime
      assert_eq(told(bench.process().receive(paid("b", 6L))), "waiting")
      bench.ways.clear()
      assert_eq(one.desk.received_round(Counts::new(), halt).did, 1)
      bench.sets("b1", "lapses", 900L)
      assert_eq(one.desk.due_round(Counts::new(), halt).did, 1)
      bench.bill("n2")
      assert_eq(one.once(), 1)
      assert_eq(bench.stands("n2"), "Held, answered")
      assert_eq(bench.stands("n1"), "Asking, asked")
      answers.val = true
    })
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(bench.did, [
      "a 5", "b 6", "b1 Lapse", "n2 completed", "n1 completed",
    ])
  })
}

///|
/// How it ends with whoever is before the others in the line.
priv enum Ends {
  GoesWrong
  Stopped
  TooLate
}

///|
async test "whatever becomes of the one before, those who wait for their turn are done" {
  for ends in [Ends::GoesWrong, Stopped, TooLate] {
    on_both("line_ends", async fn(bench) {
      let hold = Hold::none()
      let desk = bench.in_line(hold~)
      let halt = @run.Halt::new()
      let at_it = Ref(false)
      let all_wait = Ref(false)
      let given_up = Ref(false)
      // Whoever is first is in the middle of it, with his transaction open.
      hold.landed = Some(async fn() {
        at_it.val = true
        if ends is GoesWrong {
          until("the others wait for him", () => all_wait.val)
          raise @run.Broken("a fault")
        }
        @async.sleep(Never)
      })
      let answers : Map[String, String] = Map([])
      @async.with_task_group(async fn(group) {
        let first = group.spawn(
          async fn() {
            match ends {
              TooLate => {
                // His time may be over before he is at it. Then he tells it once more.
                while !at_it.val {
                  ignore(
                    @async.with_timeout_opt(2_000, () => {
                      desk.receive(paid("a", 1L))
                    }),
                  )
                }
                given_up.val = true
              }
              _ => ignore(desk.receive(paid("a", 1L)))
            }
          },
          allow_failure=true,
        )
        until("the first is at it", () => at_it.val)
        for name in ["b", "c"] {
          group.spawn_bg(async fn() {
            answers[name] = told(desk.receive(paid(name, 1L)))
          })
        }
        // On SQLite they cannot even be written down as long as a transaction is open.
        if bench.driver.dialect() is Postgres {
          // On a machine that is very busy his time may be over before they have come.
          until("the others wait", () => desk.waiting() == 3 || given_up.val)
        }
        all_wait.val = true
        if ends is Stopped {
          first.cancel()
        }
      })
      assert_eq(answers.get("b"), Some("done"))
      assert_eq(answers.get("c"), Some("done"))
      // What was before them was not done and is not lost: it is done before them.
      assert_eq(bench.did.length(), 3)
      assert_eq(bench.did[0], "a 1")
      assert_eq(bench.lines(), 3L)
      assert_eq(desk.waiting(), 0)
      assert_eq(desk.received_round(Counts::new(), halt), {
        did: 0,
        more: false,
        next_at: None,
      })
    })
  }
}

///|
async test "whoever does not wait for his turn any more leaves the line as it was" {
  on_both("line_leaves", async fn(bench) {
    let desk = bench.in_line()
    let answers : Map[String, String] = Map([])
    @async.with_task_group(async fn(group) {
      let tasks : Array[@async.Task[Unit]] = []
      while_somebody_is_at_it(desk, async fn() {
        for i, name in ["a", "b", "c"] {
          tasks.push(
            group.spawn(
              async fn() { answers[name] = told(desk.receive(paid(name, 1L))) },
              allow_failure=true,
            ),
          )
          until("he waits", () => desk.waiting() == i + 1)
        }
        tasks[1].cancel()
        until("he has left", () => desk.waiting() == 2)
      })
    })
    assert_eq(answers, { "a": "done", "c": "done" })
    // It was written down before he left, and is done in its turn.
    assert_eq(bench.did, ["a 1", "b 1", "c 1"])
    assert_eq(desk.waiting(), 0)
  })
}

///|
/// The other does it because it is the earliest. What is handed over is all there is to know of it: the event,
/// the code, and that it was done now and not before.
async test "whoever finds it done by another of the process is told what he would have been told" {
  let tellings = [
    paid("a", 1L),
    paid("b", 2L),
    answered("b1", Completed(receipt)),
    answered("b2", Failed(code="no_money", message="")),
    paid("c", 3L),
  ]
  let sets = (bench : Bench) => {
    bench.ways["b 2"] = Says("too_little")
    bench.ways["b2 failed no_money"] = Says("moved_on")
  }
  let by_himself : Array[String] = []
  on_both("line_alone", async fn(bench) {
    sets(bench)
    // The first id is that of whoever does all of them, below.
    bench.ids = 1
    for one in tellings {
      by_himself.push(@debug.to_string(bench.process().receive(one)))
    }
  })
  let handed_over : Array[String] = []
  on_both("line_other", async fn(bench) {
    sets(bench)
    let desk = bench.in_line()
    let heard = Array::make(tellings.length(), "")
    let did = Ref(0)
    @async.with_task_group(async fn(group) {
      while_somebody_is_at_it(desk, async fn() {
        // It is the first in the line, and the latest by its time: before it, it does all the others.
        bench.now = 9000L
        group.spawn_bg(async fn() {
          assert_eq(told(desk.receive(paid("z", 9L))), "done")
          did.val = bench.did.length()
        })
        until("it waits", () => desk.waiting() == 1)
        bench.now = 1000L
        for i, one in tellings {
          group.spawn_bg(async fn() {
            heard[i] = @debug.to_string(desk.receive(one))
          })
          until("the next waits", () => desk.waiting() == i + 2)
        }
        bench.now = 9000L
      })
    })
    // All were done by it.
    assert_eq(did.val, 4)
    handed_over.append(heard)
  })
  assert_eq(handed_over, by_himself)
  let all = by_himself.join("\n")
  for
    word in [
      "Refused({ code: \"too_little\" })", "Refused({ code: \"moved_on\" })", "of r1002",
    ] {
    assert_true(all.contains(word), msg="no \{word} in \{all}")
  }
}

///|
/// A round with nothing to do only looks, without a transaction. What comes right after it has looked is found
/// by the next, and that comes when the next moment does, and no later than a loop with nothing to do rests.
async test "what comes right after a round has looked is found by the next one" {
  on_both("line_look", async fn(bench) {
    let halt = @run.Halt::new()
    let other = Other::new(replies=[Completed(receipt)])
    let loops = bench.loops(other, "one")
    let nothing : @run.Round = { did: 0, more: false, next_at: None, }
    assert_eq(loops.desk.received_round(loops.counts, halt), nothing)
    assert_eq(loops.desk.due_round(loops.counts, halt), nothing)
    assert_eq(loops.sender.deliver_round(halt), nothing)
    // Of what nobody has told a moment for, nobody knows when it comes.
    assert_eq(loops.rest(None), loops.idle)
    bench.ways["a 1"] = NoTime
    assert_eq(told(bench.process().receive(paid("a", 1L))), "waiting")
    bench.ways.clear()
    bench.sets("b1", "lapses", bench.now)
    bench.bill("n1")
    assert_eq(loops.desk.received_round(loops.counts, halt).did, 1)
    assert_eq(loops.desk.due_round(loops.counts, halt).did, 1)
    assert_eq(loops.sender.deliver_round(halt).did, 1)
    // A moment that is known is waited for, to the millisecond, and never beyond the usual rest.
    for left in [1L, 19L, 25L, 1_000_000L] {
      bench.sets("b2", "reminds", bench.now + left)
      let round = loops.desk.due_round(loops.counts, halt)
      assert_eq((round.did, round.next_at), (0, Some(bench.now + left)))
      let long = { ..loops, idle: Idle, }
      let rests = long.rest(round.next_at)
      assert_true(
        rests <= Idle && (rests == Breath || rests.to_int64() <= left),
      )
      bench.now += left
      assert_eq(loops.desk.due_round(loops.counts, halt).did, 1)
    }
  })
}
