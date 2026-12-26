// The connection is lost at the very moment a transaction is to commit, or a statement that stands by itself
// is under way. Nobody can tell from the error whether it was done, so each of these is run both ways: it had
// been, and it had not.

///|
priv enum Loss {
  Committed
  NotCommitted
}

///|
/// Goes to the database as `inner` does, and loses one connection while it commits or a statement that stands
/// by itself is under way.
priv struct Losing {
  inner : &@driver.DatabaseDriver
  mut loss : Loss?
  /// How many commits and statements by themselves go well before that one.
  mut after : Int32
  /// How many go well after it before one more is lost. None where that is the only one.
  mut again : Int32?
  /// Whether those count as well that only read, and the dispatches.
  mut reads : Bool
  /// What the driver says then.
  mut says : @driver.DriverError
}

///|
fn Losing::loses(
  self : Losing,
  loss : Loss,
  after~ : Int32,
  again? : Int32,
  reads~ : Bool = false,
) -> Unit {
  self.loss = Some(loss)
  self.after = after
  self.again = again
  self.reads = reads
}

///|
/// How it is lost, if it is now.
fn Losing::now(self : Losing) -> Loss? {
  if self.loss is Some(_) && self.after > 0 {
    self.after -= 1
    return None
  }
  let loss = self.loss
  match self.again {
    Some(n) => {
      self.after = n
      self.again = None
    }
    None => self.loss = None
  }
  loss
}

///|
/// The same for a statement that stands by itself.
fn Losing::now_with(self : Losing, sql : String) -> Loss? {
  if self.reads ||
    ["UPDATE ", "DELETE ", "INSERT "].iter().any(word => sql.contains(word)) {
    self.now()
  } else {
    None
  }
}

///|
/// Whether it has come to that.
fn Losing::has_lost(self : Losing) -> Bool {
  self.loss is None
}

///|
impl @driver.DatabaseDriver for Losing with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for Losing with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for Losing with fn query(self, sql, params) {
  match self.now_with(sql) {
    None => return self.inner.query(sql, params)
    Some(Committed) => ignore(self.inner.query(sql, params))
    Some(NotCommitted) => ()
  }
  raise self.says
}

///|
impl @driver.DatabaseDriver for Losing with fn execute(self, sql, params) {
  match self.now_with(sql) {
    None => return self.inner.execute(sql, params)
    Some(Committed) => ignore(self.inner.execute(sql, params))
    Some(NotCommitted) => ()
  }
  raise self.says
}

///|
impl @driver.DatabaseDriver for Losing with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for Losing with fn commit(self, tx) {
  match self.now() {
    None => return self.inner.commit(tx)
    Some(Committed) => self.inner.commit(tx)
    Some(NotCommitted) => self.inner.rollback(tx)
  }
  raise self.says
}

///|
impl @driver.DatabaseDriver for Losing with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for Losing with fn close(self) {
  self.inner.close()
}

///|
/// The same for a dispatch. It has a connection of its own, and says so in its own way.
async fn Losing::dispatches(
  self : Losing,
  dispatch : async (@run.Cause) -> @run.Outcome,
  cause : @run.Cause,
) -> @run.Outcome {
  let loss = if self.reads { self.now() } else { None }
  if loss is Some(NotCommitted) {
    raise @run.Broken(@run.not_known_whether_committed)
  }
  let outcome = dispatch(cause)
  if loss is Some(Committed) {
    raise @run.Broken(@run.not_known_whether_committed)
  }
  outcome
}

///|
/// Runs it on both databases and both ways, and tells of all that went wrong and not only of the first.
async fn both_ways(
  name : String,
  f : async (Bench, Desk, Losing, Loss) -> Unit,
) -> Unit {
  let wrong = []
  let one = async fn(
    at : String,
    driver : &@driver.DatabaseDriver,
    loss : Loss,
  ) {
    let bench = Bench::new(driver)
    let losing = Losing::{
      inner: driver,
      loss: None,
      after: 0,
      again: None,
      reads: false,
      says: ConnectionFailed("a test"),
    }
    let desk = bench.process()
    let desk : Desk = {
      ..desk,
      driver: losing,
      dispatch: cause => losing.dispatches(desk.dispatch, cause),
    }
    f(bench, desk, losing, loss) catch {
      _ if @async.is_being_cancelled() => raise Down
      @run.Stop::Again(why) => wrong.push("\{at}: again: \{why}")
      @run.Stop::Broken(why) => wrong.push("\{at}: broken: \{why}")
      err => wrong.push("\{at}: \{err}")
    }
  }
  for way in [(Loss::Committed, "committed"), (NotCommitted, "not_committed")] {
    let (loss, word) = way
    let lite = @driver.SqliteDriver::open_memory()
    one("SQLite, \{word}", lite, loss)
    @driver.DatabaseDriver::close(lite)
    @driver.with_isolated_pg_db("outside_lost_\{name}_\{word}", async fn(pg) {
      one("PostgreSQL, \{word}", pg, loss)
    })
  }
  if !wrong.is_empty() {
    fail(wrong.join("\n"))
  }
}

///|
/// The same desk where a request may be sent once and never again.
fn Desk::sends_once(self : Desk) -> Desk {
  {
    ..self,
    program: {
      ..self.program,
      processes: self.program.processes.map(p => { ..p, times: 1, }),
    },
  }
}

///|
/// A round as the loops do it: where the database has no time, the next one looks at everything anew.
async fn in_a_loop(round : async () -> @run.Round) -> Unit {
  let _ = round() catch {
    @run.Stop::Again(_) => return
    err => raise err
  }
}

///|
/// What comes first of all that was received is done.
async fn Desk::does_first(self : Desk) -> Heard {
  let pass = Pass::new(None, now=(self.clock)())
  self.do_next(pass, self.first(pass, @int64.MAX_VALUE, None))
}

///|
/// The timer that is due first, and whether it may still be tried.
async fn Desk::due_first(self : Desk) -> (Due, Bool, Pass) {
  let pass = Pass::new(None, now=(self.clock)())
  guard self.next_due(pass, (self.clock)()) is Timer(due, may) else {
    fail("no timer is due")
  }
  (due, may, pass)
}

///|
/// What somebody is told who has asked for something.
async fn said_to_him(f : async () -> String) -> String {
  f() catch {
    @run.Stop::Refused(why, ..) => why.code
    @run.Stop::Broken(why) => why
    err => raise err
  }
}

///|
async fn Bench::one_word(self : Bench, sql : String) -> String {
  let rows = self.driver.query(sql, [])
  match rows {
    [row] =>
      match row.get_at(0) {
        Some(Text(s)) => s
        Some(Int(n)) => "\{n}"
        _ => "nothing"
      }
    _ => "\{rows.length()} rows"
  }
}

///|
let looks_first = "the connection was lost while this was to commit, and it may have been done: look at what is left over before you ask for it again"

///|
async test "a request that may be sent once is sent, though nobody knows whether that was written down" {
  both_ways("sent_once", async fn(bench, desk, losing, loss) {
    let other = Other::new(replies=[Completed(receipt)])
    let one = Sender::new(
      desk.sends_once(),
      "one",
      [other.handler()],
      longest=10_000,
    )
    bench.bill("n1")
    // It is taken; then it is written down that it is sent.
    losing.loses(loss, after=1)
    assert_eq(one.once(), 1)
    assert_true(losing.has_lost())
    assert_eq(other.sent, [
      "1 {\"amount\":5,\"payer\":\"Ann\",\"title\":\"Acme\"}",
    ])
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(
      bench.one_word(
        "SELECT \"tries\" FROM \"_Request_\" WHERE \"host_id\" = 'n1'",
      ),
      "1",
    )
    assert_eq(left(desk), [])
  })
}

///|
async test "what was taken is sent now, though nobody knows whether it was taken" {
  both_ways("taken", async fn(bench, desk, losing, loss) {
    let other = Other::new(replies=[Completed(receipt), Completed(receipt)])
    let one = Sender::new(desk, "one", [other.handler()], longest=10_000)
    bench.bill("n1")
    bench.bill("n2")
    losing.loses(loss, after=0)
    assert_eq(one.once(), 2)
    assert_true(losing.has_lost())
    assert_eq(other.keys.length(), 2)
    assert_eq(other.sent.length(), 2)
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(bench.stands("n2"), "Held, answered")
  })
}

///|
async test "what was taken in the same moment before is not taken for what is taken now" {
  both_ways("taken_twice", async fn(bench, desk, losing, loss) {
    let one = Sender::new(desk, "one", [Other::new().handler()], longest=10_000)
    bench.bill("n1")
    assert_eq(one.take().map(lease => lease.host.id), ["n1"])
    bench.bill("n2")
    losing.loses(loss, after=0)
    assert_eq(one.take().map(lease => lease.host.id), ["n2"])
    assert_true(losing.has_lost())
  })
}

///|
async test "whoever wants something sent again is told to look first" {
  both_ways("send_again", async fn(bench, desk, losing, loss) {
    let one = Sender::new(desk, "one", [Other::new().handler()], longest=10_000)
    bench.bill("n1")
    bench.run(
      "UPDATE \"_Request_\" SET \"shape\" = REPLACE(\"shape\", 'whole number', 'number with 2 digits after the point')",
    )
    assert_eq(one.once(), 1)
    let id = desk.leftovers(clerk)[0].id
    losing.loses(loss, after=1)
    assert_eq(said_to_him(() => told(desk.try_again(clerk, id))), looks_first)
    assert_true(losing.has_lost())
    // He looks, and sees which it was.
    match loss {
      Committed => {
        assert_eq(left(desk), [])
        assert_eq(bench.stands("n1"), "Asking, to_send")
      }
      NotCommitted => {
        assert_eq(left(desk), [("Collect", "content_otherwise: amount")])
        assert_eq(bench.stands("n1"), "Asking, left")
        assert_eq(told(desk.try_again(clerk, id)), "waiting")
        assert_eq(bench.stands("n1"), "Asking, to_send")
      }
    }
  })
}

///|
async test "whoever closes something is told to look first" {
  both_ways("closed", async fn(bench, desk, losing, loss) {
    bench.ways["a 5"] = Says("too_many")
    assert_eq(told(desk.receive(paid("a", 5L))), "too_many")
    let id = desk.leftovers(clerk)[0].id
    losing.loses(loss, after=0)
    assert_eq(
      said_to_him(async fn() {
        desk.close(clerk, id, "enough")
        "closed"
      }),
      looks_first,
    )
    assert_true(losing.has_lost())
    if loss is NotCommitted {
      assert_eq(left(desk), [("Paid", "too_many")])
      desk.close(clerk, id, "enough")
    }
    assert_eq(left(desk), [])
    assert_eq(
      bench.one_word("SELECT \"reason\" FROM \"_Received_\""),
      "clerk clerk: enough",
    )
  })
}

///|
async test "whoever wants a timer to go off again is told to look first" {
  both_ways("fire_again", async fn(bench, desk, losing, loss) {
    let one : Runs = { desk, counts: Counts::new(), }
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    bench.ways["b1 Lapse"] = Says("too_many")
    assert_eq(one.due(), 1)
    let id = desk.leftovers(clerk)[0].id
    bench.ways.clear()
    losing.loses(loss, after=1)
    assert_eq(said_to_him(() => told(desk.try_again(clerk, id))), looks_first)
    assert_true(losing.has_lost())
    match loss {
      // It is due again, and goes off.
      Committed => {
        assert_eq(left(desk), [])
        assert_eq(one.due(), 1)
      }
      NotCommitted => {
        assert_eq(left(desk), [("Lapse", "too_many")])
        assert_eq(one.due(), 0)
        assert_eq(told(desk.try_again(clerk, id)), "done")
      }
    }
    assert_eq(bench.did, ["b1 Lapse"])
  })
}

///|
async test "what has ended the process too often is not tried once more" {
  both_ways("too_often", async fn(bench, desk, losing, loss) {
    bench.ways["a 5"] = NoTime
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways.clear()
    bench.run("UPDATE \"_Received_\" SET \"tries\" = 3")
    bench.now += 60_000L
    losing.loses(loss, after=0)
    assert_eq(told(desk.does_first()), "kept_for_review")
    assert_true(losing.has_lost())
    assert_eq(bench.did, [])
    assert_eq(left(desk), [("Paid", "gave_up")])
  })
}

///|
async test "a timer that has ended the process too often is not tried once more" {
  both_ways("due_too_often", async fn(bench, desk, losing, loss) {
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    for _ in 0..<3 {
      let (_, may, _) = desk.due_first()
      assert_true(may)
      bench.now += 60_000L
    }
    losing.loses(loss, after=0)
    let (due, may, pass) = desk.due_first()
    assert_eq(told(desk.fire(due, pass, may)), "kept_for_review")
    assert_true(losing.has_lost())
    assert_eq(bench.did, [])
    assert_eq(left(desk), [("Lapse", "gave_up")])
  })
}

///|
async test "what is received is kept once" {
  both_ways("kept", async fn(bench, desk, losing, loss) {
    losing.loses(loss, after=0)
    assert_eq(told(desk.receive(paid("a", 5L))), "done")
    assert_true(losing.has_lost())
    assert_eq(bench.did, ["a 5"])
    assert_eq(bench.one_word("SELECT count(*) FROM \"_Received_\""), "1")
  })
}

///|
async test "what is concluded is told as it was concluded" {
  both_ways("concluded", async fn(bench, desk, losing, loss) {
    bench.ways["a 5"] = NoTime
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways["a 5"] = Says("too_many")
    // It is begun; then it is refused.
    losing.loses(loss, after=1)
    assert_eq(told(desk.does_first()), "too_many")
    assert_true(losing.has_lost())
    assert_eq(bench.did, [])
    assert_eq(left(desk), [("Paid", "too_many")])
  })
}

///|
async test "what the other side has accepted is not taken for unanswered" {
  both_ways("accepted", async fn(bench, desk, losing, loss) {
    let other = Other::new(replies=[Accepted])
    let one = Sender::new(
      desk.sends_once(),
      "one",
      [other.handler()],
      longest=10_000,
    )
    bench.bill("n1")
    // It is taken, and written down that it is sent; then that the other side has it.
    losing.loses(loss, after=2)
    assert_eq(one.once(), 1)
    assert_true(losing.has_lost())
    assert_eq(bench.stands("n1"), "Asking, accepted")
    other.answers.push(Completed(receipt))
    bench.now += 60_000L
    assert_eq(one.once(), 1)
    assert_eq(bench.stands("n1"), "Held, answered")
    assert_eq(other.sent.length(), 1)
    assert_eq(left(desk), [])
  })
}

///|
async test "what is to be sent again later is put back until then" {
  both_ways("put_back", async fn(bench, desk, losing, loss) {
    // It says nothing the first time.
    let other = Other::new()
    let one = Sender::new(desk, "one", [other.handler()], longest=10_000)
    bench.bill("n1")
    losing.loses(loss, after=2)
    assert_eq(one.once(), 1)
    assert_true(losing.has_lost())
    assert_eq(
      bench.one_word(
        "SELECT \"next_at\" FROM \"_Request_\" WHERE \"host_id\" = 'n1' AND \"holder\" IS NULL",
      ),
      "\{bench.now + 200_000L}",
    )
  })
}

///|
async test "what somebody has chosen is done" {
  both_ways("chosen", async fn(bench, desk, losing, loss) {
    bench.ways["a 5"] = Says("too_many")
    assert_eq(told(desk.receive(paid("a", 5L))), "too_many")
    let id = desk.leftovers(clerk)[0].id
    bench.ways.clear()
    losing.loses(loss, after=0)
    assert_eq(told(desk.try_again(clerk, id)), "done")
    assert_true(losing.has_lost())
    assert_eq(bench.did, ["a 5"])
    assert_eq(left(desk), [])
  })
}

///|
async test "that a row could not go where nothing is known is over once it has" {
  both_ways("settled", async fn(bench, desk, losing, loss) {
    let other = Other::new()
    let one = Sender::new(
      desk.sends_once(),
      "one",
      [other.handler()],
      longest=10_000,
    )
    bench.bill("n1")
    bench.ways["n1 unknown"] = Breaks
    assert_eq(one.once(), 1)
    bench.now += 600_000L
    assert_eq(one.once(), 1)
    assert_eq(left(desk), [("Collect", "unknown_undone")])
    bench.ways.clear()
    bench.now += 60_000L
    // It is taken, and looked at; it goes there, and that is what is lost.
    losing.loses(loss, after=2)
    assert_eq(one.once(), 1)
    assert_true(losing.has_lost())
    assert_eq(bench.stands("n1"), "Unclear, asked")
    assert_eq(left(desk), [])
  })
}

///|
async test "what came to its end does not count as one that ended the process" {
  both_ways("came_back", async fn(bench, desk, losing, loss) {
    bench.ways["a 5"] = NoTime
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    losing.loses(loss, after=1)
    bench.now += 60_000L
    assert_eq(told(desk.does_first()), "waiting")
    assert_true(losing.has_lost())
    assert_eq(bench.one_word("SELECT \"tries\" FROM \"_Received_\""), "0")
  })
}

///|
async test "a timer that was given up goes off when somebody wants it to" {
  both_ways("due_came_back", async fn(bench, desk, losing, loss) {
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    for _ in 0..<3 {
      let (_, may, _) = desk.due_first()
      assert_true(may)
      bench.now += 60_000L
    }
    // It is counted, and somebody is told; then the count is taken away.
    losing.loses(loss, after=2)
    let (due, may, pass) = desk.due_first()
    assert_eq(told(desk.fire(due, pass, may)), "kept_for_review")
    assert_true(losing.has_lost())
    let id = desk.leftovers(clerk)[0].id
    assert_eq(told(desk.try_again(clerk, id)), "done")
    assert_eq(bench.did, ["b1 Lapse"])
  })
}

///|
async test "somebody is told of an answer that is not as declared" {
  both_ways("bad_answer", async fn(bench, desk, losing, loss) {
    losing.loses(loss, after=0)
    let said = said_to_him(() => {
      told(desk.receive(answered("b1", Completed({ "receipt": Int(5L) }))))
    })
    assert_true(losing.has_lost())
    assert_true(said.contains("is not as declared"))
    assert_eq(left(desk), [("Collect", "bad_answer")])
    ignore(bench)
  })
}

///|
/// Everything there is to be done once: an answer that is taken back and one that waits for it, a report, two
/// timers, and two requests of which each may be sent once.
async fn Bench::everything(self : Bench, desk : Desk) -> Unit {
  self.ways["b1 failed no"] = Says("too_late")
  assert_eq(self.hears(desk, failed("no")), "too_late")
  assert_eq(self.hears(desk, Completed(receipt)), "kept_for_review")
  self.ways.clear()
  self.ways["a 5"] = NoTime
  assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
  self.ways.clear()
  // Somebody wants the first of them done; that leaves the way free for the other.
  self.run(
    "UPDATE \"_Received_\" SET \"conclusion\" = NULL, \"reason\" = NULL, \"status\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \"reason\" = 'too_late'",
  )
  self.sets("b2", "lapses", 2000L)
  self.now = 2000L
  self.bill("n1")
  self.bill("n2")
}

///|
/// Nothing of this can be done: a report that a rule refuses and one that fails each time, a timer of each
/// kind, and two requests of which nothing is heard; of one the row cannot even go where nothing is known.
async fn Bench::nothing_goes(self : Bench, desk : Desk) -> Unit {
  self.ways["a 5"] = NoTime
  self.ways["c 7"] = NoTime
  assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
  self.now += 1L
  assert_eq(told(desk.receive(paid("c", 7L))), "waiting")
  self.ways["a 5"] = Says("too_many")
  self.ways["c 7"] = Breaks
  self.ways["b1 Lapse"] = Says("too_early")
  self.ways["b2 Lapse"] = Breaks
  self.ways["n2 unknown"] = Says("no_way")
  self.sets("b1", "lapses", 2000L)
  self.sets("b2", "lapses", 2001L)
  self.now = 2002L
  self.bill("n1")
  self.bill("n2")
}

///|
/// Begins with nothing, sets it all up, and lets the loops do it, with a connection lost, and maybe one more
/// after it; or with none. Gives what has come of it, and whether they were all lost.
async fn Bench::through(
  self : Bench,
  desk : Desk,
  losing : Losing,
  loss : (Loss, Int32, Int32?)?,
  set_up : async () -> Unit,
  replies~ : Array[@code.Reply],
  rounds~ : Int32,
) -> (Array[Array[String]], Bool) {
  for table in ["_Received_", "_Trouble_", "_Personal_", "did"] {
    self.run("DELETE FROM \"\{table}\"")
  }
  self.run("DELETE FROM \"_Request_\" WHERE \"host_id\" LIKE 'n%'")
  self.run("DELETE FROM \"Bill\" WHERE \"id\" LIKE 'n%'")
  self.run("DELETE FROM \"Firm\" WHERE \"id\" LIKE 'fn%'")
  self.run("UPDATE \"Bill\" SET \"state\" = 'Asking', \"lapses\" = NULL")
  self.did.clear()
  self.ways.clear()
  self.now = 1000L
  let other = Other::new(replies~)
  let one = Sender::new(desk, "one", [other.handler()], longest=10_000)
  let counts = Counts::new()
  set_up()
  if loss is Some((loss, at, again)) {
    losing.loses(loss, after=at, again?, reads=true)
  }
  let halt = @run.Halt::new()
  for _ in 0..<rounds {
    in_a_loop(() => desk.received_round(counts, halt))
    in_a_loop(() => desk.due_round(counts, halt))
    in_a_loop(() => one.deliver_round(halt))
    self.now += 60_000L
  }
  let lost = losing.has_lost()
  losing.loss = None
  let words = async fn(sql : String) {
    let rows = self.driver.query(sql, [])
    rows.map(row => {
      match (row.get_at(0), row.get_at(1)) {
        (Some(Text(a)), Some(Text(b))) => "\{a} \{b}"
        _ => "?"
      }
    })
  }
  let out = [
    self.did.copy(),
    ["\{other.sent.length()} sent"],
    left(desk).map(l => "\{l.0} \{l.1}"),
    words("SELECT \"id\", \"state\" FROM \"Bill\""),
    words("SELECT \"host_id\", \"step\" FROM \"_Request_\""),
    words(
      "SELECT \"kind\", \"at\" FROM \"_Trouble_\" WHERE \"closed_at\" IS NULL",
    ),
  ]
  for all in out {
    all.sort()
  }
  (out, lost)
}

///|
/// It comes to `right` wherever a connection is lost, and where one more is lost after it, `gaps` places later
/// at most.
async fn Bench::wherever(
  self : Bench,
  desk : Desk,
  losing : Losing,
  loss : Loss,
  set_up : async () -> Unit,
  replies~ : () -> Array[@code.Reply],
  rounds~ : Int32,
  right~ : Array[Array[String]],
  more_than~ : Int32,
  gaps~ : Int32 = 1,
) -> Unit {
  let wrong = []
  for again in [None, ..Array::makei(gaps, i => Some(i))] {
    for at = 0; ; at = at + 1 {
      let (found, lost) = self.through(
        desk,
        losing,
        Some((loss, at, again)),
        set_up,
        replies=replies(),
        rounds~,
      )
      if found != right {
        wrong.push("lost at \{at}, and again \{Repr(again)}: \{Repr(found)}")
      }
      // There is nothing left in which it could be lost.
      if !lost {
        assert_true(at > more_than)
        break
      }
    }
  }
  if !wrong.is_empty() {
    fail(wrong.join("\n"))
  }
}

///|
async test "wherever a connection is lost, everything is done once and nothing is left to anybody" {
  both_ways("everywhere", async fn(bench, desk, losing, loss) {
    let desk = desk.sends_once()
    let set_up = () => bench.everything(desk)
    let replies = () => [@code.Reply::Completed(receipt), Completed(receipt)]
    let (right, _) = bench.through(
      desk,
      losing,
      None,
      set_up,
      replies=replies(),
      rounds=4,
    )
    // Shorter words come first.
    @debug.assert_eq(right[:3].to_owned(), [
      [
        "a 5", "b2 Lapse", "b1 failed no", "n1 completed", "n2 completed", "b1 turned completed",
      ],
      ["2 sent"],
      ["Collect turned"],
    ])
    bench.wherever(
      desk,
      losing,
      loss,
      set_up,
      replies~,
      rounds=4,
      right~,
      more_than=40,
    )
  })
}

///|
async test "wherever a connection is lost, somebody is told of what cannot be done" {
  both_ways("nothing_goes", async fn(bench, desk, losing, loss) {
    let desk = desk.sends_once()
    let set_up = () => bench.nothing_goes(desk)
    let (right, _) = bench.through(
      desk,
      losing,
      None,
      set_up,
      replies=[],
      rounds=14,
    )
    @debug.assert_eq(right[:3].to_owned(), [
      [],
      ["2 sent"],
      [
        "Paid gave_up", "Lapse gave_up", "Paid too_many", "Lapse too_early", "Collect unknown_undone",
      ],
    ])
    bench.wherever(
      desk,
      losing,
      loss,
      set_up,
      replies=() => [],
      rounds=14,
      right~,
      more_than=150,
    )
  })
}

///|
async test "wherever a connection is lost, what waits for an answer that comes too late is let go" {
  both_ways("too_late", async fn(bench, desk, losing, loss) {
    let set_up = async fn() {
      bench.ways["b1 failed no"] = Says("too_late")
      assert_eq(bench.hears(desk, failed("no")), "too_late")
      assert_eq(bench.hears(desk, Completed(receipt)), "kept_for_review")
      bench.ways.clear()
      // The row goes on by itself; then somebody wants the first of them done after all.
      bench.run("UPDATE \"Bill\" SET \"state\" = 'Off' WHERE \"id\" = 'b1'")
      bench.run(
        "UPDATE \"_Received_\" SET \"conclusion\" = NULL, \"reason\" = NULL, \"status\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \"reason\" = 'too_late'",
      )
    }
    let (right, _) = bench.through(
      desk,
      losing,
      None,
      set_up,
      replies=[],
      rounds=4,
    )
    @debug.assert_eq(right[:3].to_owned(), [
      ["b1 turned completed"],
      ["0 sent"],
      ["Collect turned"],
    ])
    bench.wherever(
      desk,
      losing,
      loss,
      set_up,
      replies=() => [],
      rounds=4,
      right~,
      more_than=5,
      gaps=8,
    )
  })
}

///|
async test "a transaction of which nobody knows whether it has committed is not done again by itself" {
  both_ways("not_again", async fn(bench, desk, losing, loss) {
    for
      says in (
        [
          ConnectionFailed("a test"),
          QueryFailed(sqlstate=None, message="a test"),
          QueryFailed(sqlstate=Some("57P01"), message="a test"),
        ] : Array[@driver.DriverError]) {
      bench.run("DELETE FROM \"did\"")
      let mut times = 0
      losing.says = says
      losing.loses(loss, after=0)
      let mut stopped = false
      desk.within(async fn(tx) {
        times += 1
        ignore(
          tx.execute(
            "INSERT INTO \"did\" (\"what\", \"received\") VALUES ('x', '')",
            [],
          ),
        )
      }) catch {
        @run.Stop::Again(_) | @run.Stop::Broken(_) => stopped = true
        err => raise err
      }
      assert_eq((times, stopped), (1, true))
      assert_eq(bench.lines(), if loss is Committed { 1L } else { 0L })
    }
  })
}

///|
async test "what is lost before it is to commit, or is rolled back by the database, is done again" {
  both_ways("again", async fn(bench, desk, losing, loss) {
    let mut times = 0
    if loss is NotCommitted {
      losing.says = RetryableConflict(sqlstate=Some("40001"), message="a test")
      losing.loses(NotCommitted, after=0)
    }
    desk.within(async fn(tx) {
      times += 1
      ignore(
        tx.execute(
          "INSERT INTO \"did\" (\"what\", \"received\") VALUES ('x', '')",
          [],
        ),
      )
      if times == 1 && loss is Committed {
        raise @driver.DriverError::ConnectionFailed("a test")
      }
    })
    assert_eq(times, 2)
    assert_eq(bench.lines(), 1L)
  })
}

///|
async test "whoever stops while it is not known whether he gave back what he had stops all the same" {
  both_ways("give_back", async fn(bench, desk, losing, loss) {
    let other = Other::new()
    let sender = Sender::new(desk, "one", [other.handler()], longest=10_000)
    bench.bill("n1")
    for lease in sender.take() {
      sender.idle[lease.key()] = lease
    }
    let loops : Loops = {
      desk,
      sender,
      counts: Counts::new(),
      blobs: _ => { did: 0, more: false, next_at: None, },
      idle: 20,
    }
    let halt = @run.Halt::new()
    halt.ask()
    losing.loses(loss, after=0)
    loops.run(halt)
    assert_true(losing.has_lost())
    assert_eq(other.sent, [])
  })
}
