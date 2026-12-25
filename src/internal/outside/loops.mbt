// What runs in the background. Whoever starts it decides in which process and in which task: nothing
// of this happens unless somebody does. Several processes may run it on one database: a request is
// had by one of them at a time, and of two that do the same timer or the same report one finds that
// it is done.

///|
/// How long a loop with nothing to do waits before it looks again, in milliseconds.
const Idle : Int32 = 1_000

///|
/// Not even a loop that has been told of something for this very moment looks again sooner.
const Breath : Int32 = 20

///|
/// So many take requests, each some at a time. One other side that is slow holds up one of them.
const Senders : Int32 = 4

///|
/// The rounds of one process, and what they share.
priv struct Loops {
  desk : Desk
  sender : Sender
  counts : Counts
  /// Takes away the large objects nothing points at any more.
  blobs : async (@run.Halt) -> @run.Round
  idle : Int32
}

///|
/// Goes on until `halt` is asked. Then each loop finishes the one thing it is at, and what was taken
/// and not sent is given back. `Outdated` when another version has taken the database over.
///
/// A process that ends in the middle needs nothing to be put right: what was not committed has not
/// happened, what was received is there without an end, and what was sent is sent again under the
/// same key by whoever comes when its lease has run out.
async fn Loops::run(self : Loops, halt : @run.Halt) -> Unit raise @run.Stop {
  let ended : Ref[@run.Stop?] = Ref(None)
  let rounds : Array[(String, async () -> @run.Round)] = [
    ("received", () => self.desk.received_round(self.counts, halt)),
    ("due", () => self.desk.due_round(self.counts, halt)),
    ("blobs", () => (self.blobs)(halt)),
  ]
  for _ in 0..<Senders {
    rounds.push(("deliver", () => self.sender.deliver_round(halt)))
  }
  @async.with_task_group(fn(group) {
    for one in rounds {
      group.spawn_bg(() => self.go_on(one.0, one.1, halt, ended))
    }
  }) catch {
    err => raise self.desk.stop(err)
  }
  let _ = self.sender.give_back() catch {
    // Its lease runs out.
    Outdated | Again(_) => 0
    err => raise err
  }
  if ended.val is Some(stop) {
    raise stop
  }
}

///|
/// One of the loops. A round that fails does not end it, nor any other: it is tried again, and as
/// long as it fails that is among the troubles.
async fn Loops::go_on(
  self : Loops,
  name : String,
  round : async () -> @run.Round,
  halt : @run.Halt,
  ended : Ref[@run.Stop?],
) -> Unit {
  let trouble : @land.Trouble = {
    kind: "loop_failed",
    at: name,
    row: None,
    due: None,
  }
  let mut failed = false
  while !halt.asked() && ended.val is None {
    let rest = try round() catch {
      err if @async.is_being_cancelled() => raise err
      err =>
        match self.desk.stop(err) {
          Outdated => {
            ended.val = Some(Outdated)
            return
          }
          // The database has no time.
          Again(_) => self.idle
          Broken(_) | Refused(_, ..) => {
            if !failed {
              failed = self.tells(tx => {
                @land.note(
                  tx,
                  self.desk.tables,
                  trouble,
                  at=(self.desk.clock)(),
                )
              })
            }
            self.idle
          }
        }
    } noraise {
      did => {
        if failed {
          failed = !self.tells(tx => {
            @land.settle(
              tx,
              self.desk.tables,
              trouble,
              why=None,
              at=(self.desk.clock)(),
            )
          })
        }
        if did.more {
          continue
        }
        self.rest(did.next_at)
      }
    }
    self.sleep(rest, halt, ended)
  }
}

///|
/// Whether it could be written.
async fn Loops::tells(
  self : Loops,
  f : async (&@driver.TransactionConn) -> Unit,
) -> Bool {
  self.desk.within(f) catch {
    err if @async.is_being_cancelled() => raise err
    _ => return false
  }
  true
}

///|
fn Loops::rest(self : Loops, next_at : Int64?) -> Int32 {
  match next_at {
    None => self.idle
    Some(at) => {
      let left = at - (self.desk.clock)()
      if left >= self.idle.to_int64() {
        self.idle
      } else if left <= Breath.to_int64() {
        Breath
      } else {
        left.to_int()
      }
    }
  }
}

///|
/// Sleeps, but not on when it is told to stop.
async fn Loops::sleep(
  self : Loops,
  rest : Int32,
  halt : @run.Halt,
  ended : Ref[@run.Stop?],
) -> Unit {
  ignore(self)
  let mut left = rest
  while left > 0 && !halt.asked() && ended.val is None {
    let now = if left > 50 { 50 } else { left }
    @async.sleep(now)
    left -= now
  }
}
