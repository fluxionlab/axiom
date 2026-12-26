// What was received and has not ended yet: in which order it is done, and how often it is tried.
//
// Whatever is received is written down before anything is done about it, so that it is not lost
// where doing it fails. From then on it stands in the way of whatever was received after it, until
// it has ended: a later fact of the same thing would otherwise be done as if the earlier had never
// been.

///|
/// Beside this number stands the schema. `land` has the two before it.
const Inbox : Int32 = 1635279215

///|
/// Whoever writes down what was received shares this lock from before he looks at the clock until he
/// has committed. Whoever asks what came earlier has it alone for the moment of asking. So nothing
/// can turn up afterwards that bears an earlier time than what he has seen.
///
/// On SQLite one transaction that writes comes after the other anyway.
async fn inbox_lock(
  tx : &@driver.TransactionConn,
  alone~ : Bool,
) -> Unit raise @driver.DriverError {
  if tx.dialect() is Postgres {
    let kind = if alone { "" } else { "_shared" }
    let _ = tx.query(
      "SELECT pg_advisory_xact_lock\{kind}(\{Inbox}, (SELECT oid FROM pg_namespace WHERE nspname = current_schema())::int)",
      [],
    )
  }
}

///|
/// Writes it down in a transaction of its own. The time is taken when the lock is held.
async fn Desk::keep(
  self : Desk,
  cause : @plan.RootKey,
  host : @plan.RowKey?,
  their_key : String,
  by : @plan.ByPlan,
  cells : @plan.Cells,
) -> (String, @land.Kept) raise @run.Stop {
  // Told a second time it is found by their key.
  self.of_any_version(unsure=Anew, async fn(tx) {
    let owners = match (cause, host) {
      (Completed(process), Some(host)) => self.owners(tx, process, host, cells)
      _ => []
    }
    let cells = self.but_of_the_erased(tx, owners, cells)
    inbox_lock(tx, alone=false)
    let id = (self.new_id)()
    let kept = @land.keep(tx, self.tables, {
      id,
      cause,
      host,
      their_key: Some(their_key),
      at: (self.clock)(),
      by: [{ kind: by.name, id: by.id, }],
      cells,
    })
    guard cause is (Completed(process) | Failed(process)) && host is Some(host) else {
      return (id, kept)
    }
    if !(kept is Same(_)) {
      self.owned(tx, id, owners)
    }
    match kept {
      New => self.answered(tx, process, host)
      // It says the same in other words. What that means hangs on where the row stands by now, and
      // is told where the row is held.
      Other(_) if @land.standing(tx, self.tables, process~, host~, before=id)
        is Some({ conclusion: None | Some(Done), .. }) => {
        self.open_again(tx, id, "'differs'")
        return (id, New)
      }
      _ => ()
    }
    (id, kept)
  })
}

///|
/// The earliest that has not ended, received no later than this. It is certain that none earlier is
/// still being written down.
async fn Desk::first_open(
  self : Desk,
  until : Int64,
  but : Array[String],
) -> @land.Received? raise @run.Stop {
  self.within(async fn(tx) {
    inbox_lock(tx, alone=true)
    @land.earliest_open(tx, self.tables, until~, but~)
  })
}

///|
/// Does everything that comes before this one: what was received earlier, and the timers whose moment
/// came before it was received. False where one of them has not ended: then this one has to wait.
async fn Desk::done_before(
  self : Desk,
  it : @land.Received,
  pass : Pass,
) -> Bool raise @run.Stop {
  for ;; {
    match self.first(pass, it.at) {
      // Somebody else has done it meanwhile.
      Nothing => return true
      Fact(first) if first.id == it.id => return true
      next => if self.do_next(pass, next) is Waiting { return false }
    }
  }
}

///|
/// How often each thing received has failed in this process, and when that counted last. It is lost
/// with the process, and what the process was doing when it ended is counted in the database.
priv struct Counts {
  of : Map[String, (Int32, Int64)]
  /// What went wrong too often, and it could not even be written down that it did: nothing waits for
  /// it until then.
  aside : Map[String, Int64]
  /// What went wrong with it. The next round tells it.
  owed : Ref[@run.Stop?]
}

///|
fn Counts::new() -> Counts {
  { of: Map([]), aside: Map([]), owed: Ref(None), }
}

///|
/// It has ended, in whatever way.
fn Counts::over(self : Counts, id : String) -> Unit {
  self.of.remove(id)
  self.aside.remove(id)
}

///|
fn Counts::pay(self : Counts) -> Unit raise @run.Stop {
  if self.owed.val is Some(err) {
    self.owed.val = None
    raise err
  }
}

///|
/// One more failure. Two within `apart` count as one: a service that is away for a moment is not to
/// use up all attempts. True when it has failed too often.
fn Counts::failed(
  self : Counts,
  id : String,
  now : Int64,
  patience : (Int32, Int64),
) -> Bool {
  let (before, last) = self.of.get(id).unwrap_or((0, now - patience.1))
  let (count, at) = if now - last >= patience.1 {
    (before + 1, now)
  } else {
    (before, last)
  }
  self.of[id] = (count, at)
  count >= patience.0
}

///|
/// What to do about something received, once this attempt is on record.
priv enum Turn {
  Go
  /// The process has ended in the middle of it too often.
  TooOften
  Ended
}

///|
/// Writes down that it is being tried, and commits that: if the process ends in the middle of it,
/// the count stays. Attempts within `apart` of the last that counted do not count.
///
/// It is given up only when the last attempt that counted is long past. Until then somebody may
/// still be at it.
async fn Desk::begin(self : Desk, id : String) -> Turn raise @run.Stop {
  let (tries, apart) = self.patience()
  let received = @names.kernel_table(Received)
  self.within(unsure=Anew, async fn(tx) {
    let now = (self.clock)()
    let counted = tx.query(
      "UPDATE \{received} SET \"tries\" = \"tries\" + 1, \"counted_at\" = \{self.parameter(1, Int)} WHERE \"id\" = \{self.parameter(2, Text(0, 0))} AND \"conclusion\" IS NULL AND (\"counted_at\" IS NULL OR \"counted_at\" <= \{self.parameter(3, Int)}) RETURNING \"tries\"",
      [Int(now), Text(id), Int(now - apart)],
    )
    if counted is [row] {
      guard row.get_at(0) is Some(Int(count)) else {
        raise @run.Broken("a count that is none")
      }
      return if count > tries.to_int64() { TooOften } else { Go }
    }
    let rows = tx.query(
      "SELECT \"conclusion\", \"tries\" FROM \{received} WHERE \"id\" = \{self.parameter(1, Text(0, 0))}",
      [Text(id)],
    )
    guard rows is [row] && row.get_at(0) is Some(Null) else { return Ended }
    // Whoever has counted beyond that gives it up, and tries it no more: he may not have heard that he
    // has counted, or has ended before he could write down that it is given up.
    if row.get_at(1) is Some(Int(count)) && count > tries.to_int64() {
      TooOften
    } else {
      Go
    }
  })
}

///|
/// This attempt came to its end, be it a bad one: the process is still there. False where somebody
/// has concluded it meanwhile.
async fn Desk::came_back(self : Desk, id : String) -> Bool raise @run.Stop {
  let done = self.within(unsure=Anew, tx => {
    tx.execute(
      "UPDATE \{@names.kernel_table(Received)} SET \"tries\" = 0 WHERE \"id\" = \{self.parameter(1, Text(0, 0))} AND \"conclusion\" IS NULL",
      [Text(id)],
    )
  })
  done.rows_affected > 0L
}

///|
/// Concludes it where the dispatch could not. False where somebody has concluded it meanwhile.
///
/// Where it said the opposite of what was answered before, the application goes on as if it had
/// never been said. That is among the troubles as well.
async fn Desk::conclude(
  self : Desk,
  it : @land.Received,
  conclusion : @land.Conclusion,
) -> Bool raise @run.Stop {
  self.within(unsure=Anew, async fn(tx) {
    guard self.ending(tx, it.id) is Some(None) else { return false }
    let at = (self.clock)()
    @land.conclude(tx, self.tables, it.id, conclusion, at~)
    if conclusion is (Refused(_) | GaveUp) &&
      answers(it) is Some((process, host, _)) &&
      @land.standing(tx, self.tables, process~, host~, before=it.id)
      is Some({ conclusion: Some(Done), .. }) {
      @land.note(tx, self.tables, turned_undone(process, host), at~)
    }
    true
  })
}

///|
fn turned_undone(process : String, host : @plan.RowKey) -> @land.Trouble {
  { kind: "turned_undone", at: process, row: Some(host), due: None, }
}

///|
/// How it has ended, in the words of the table; the row is held from here on. None where there is no
/// such row.
async fn Desk::ending(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> String?? raise @driver.DriverError {
  let hold = if tx.dialect() is Postgres { " FOR NO KEY UPDATE" } else { "" }
  let rows = tx.query(
    "SELECT \"conclusion\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.parameter(1, Text(0, 0))}\{hold}",
    [Text(id)],
  )
  guard rows is [row] else { return None }
  match row.get_at(0) {
    Some(Text(word)) => Some(Some(word))
    _ => Some(None)
  }
}

///|
/// The other side has sent it again: it stands among those that have not ended, at the time it was
/// received. Where somebody has decided about it meanwhile, that stands.
async fn Desk::reopen(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> Unit raise @driver.DriverError {
  self.open_again(tx, id, "'refused', 'gave_up'")
}

///|
async fn Desk::open_again(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
  ended : String,
) -> Unit raise @driver.DriverError {
  let _ = tx.execute(
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = NULL, \"reason\" = NULL, \"status\" = NULL, \"concluded_at\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \"id\" = \{self.parameter(1, Text(0, 0))} AND \"conclusion\" IN (\{ended})",
    [Text(id)],
  )
}

///|
/// Somebody wants this one done, of all that was told under its key. Of those that say the same
/// only one can be: the one that counted until now is put with those that differ. None where this
/// one may be tried.
async fn Desk::choose(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> @plan.RefusalPlan? raise @driver.DriverError {
  let received = @names.kernel_table(Received)
  let hold = if tx.dialect() is Postgres { " FOR NO KEY UPDATE" } else { "" }
  let rows = tx.query(
    "SELECT \"id\", \"cause\", \"conclusion\", \"at\" FROM \{received} WHERE \{self.same_key()} ORDER BY \"at\", \"id\"\{hold}",
    [Text(id), Text(id)],
  )
  guard rows.iter().find_first(r => r.get_at(0) == Some(Text(id))) is Some(mine) else {
    return Some(not_found)
  }
  match mine.get_at(2) {
    Some(Text("closed")) => return Some(already_closed)
    Some(Text("done")) => return Some(already_done)
    Some(Null) => return None
    _ => ()
  }
  let mut open = false
  let mut passed = false
  // Whether what the application has heard last says the same as this one.
  let mut heard = false
  for row in rows {
    if row.get_at(0) == Some(Text(id)) {
      passed = true
      continue
    }
    let same = row.get_at(1) == mine.get_at(1)
    match row.get_at(2) {
      // What came after it has been done: it would undo that.
      // One of which the steps could not be done may be tried once more, whatever it says.
      Some(Text("done")) =>
        heard = passed || (same && mine.get_at(2) == Some(Text("differs")))
      Some(Null) if same => open = true
      _ => ()
    }
  }
  if heard {
    return Some(already_done)
  }
  // It may be done at this very moment. Whoever wants this one closes that one first.
  if open {
    return Some(kept_waiting)
  }
  let _ = tx.execute(
    "UPDATE \{received} SET \"conclusion\" = 'differs', \"reason\" = NULL, \"status\" = NULL WHERE \{self.same_key()} AND \"id\" <> \{self.parameter(3, Text(0, 0))} AND \"cause\" = \{self.parameter(4, Text(0, 0))} AND \"conclusion\" IN ('refused', 'gave_up')",
    [Text(id), Text(id), Text(id), mine.get_at(1).unwrap_or(Null)],
  )
  self.open_again(tx, id, "'refused', 'gave_up', 'differs'")
  None
}

///|
/// The rows told under the key of this one, itself among them. The id is the first two parameters.
fn Desk::same_key(self : Desk) -> String {
  "(\"id\" = \{self.parameter(1, Text(0, 0))} OR (\"name\", \"their_key\") = (SELECT \"name\", \"their_key\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.parameter(2, Text(0, 0))}))"
}

///|
/// This answer has ended for good, done or closed: those that stood back for it are tried again.
async fn Desk::let_go(
  self : Desk,
  tx : &@driver.TransactionConn,
  it : @land.Received,
) -> Unit raise @run.Stop {
  guard answers(it) is Some((process, host, _)) else { return }
  @land.settle(
    tx,
    self.tables,
    turned_undone(process, host),
    why=None,
    at=(self.clock)(),
  )
  let _ = tx.execute(
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = NULL, \"reason\" = NULL, \"status\" = NULL, \"concluded_at\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \{self.same_key()} AND \"conclusion\" = 'refused' AND \"reason\" = '\{earlier_not_done.code}'",
    [Text(it.id), Text(it.id)],
  ) catch {
    err => raise self.stop(err)
  }
}

///|
/// Whether something waits for `let_go`. Mostly nothing does, and then nothing is written.
async fn Desk::kept_back(
  self : Desk,
  it : @land.Received,
) -> Bool raise @run.Stop {
  !self
  .glance(
    "SELECT 1 FROM \{@names.kernel_table(Received)} WHERE \{self.same_key()} AND \"id\" <> \{self.parameter(3, Text(0, 0))} AND \"conclusion\" = 'refused' LIMIT 1",
    [Text(it.id), Text(it.id), Text(it.id)],
  )
  .is_empty()
}

///|
/// This one has been done. Nobody comes back to it from here on, so those that stood back for it are let go
/// now, whether it was done just now or is found to be done: whoever has done it may not have heard so.
async fn Desk::makes_way(
  self : Desk,
  it : @land.Received,
  against~ : Bool,
) -> Unit raise @run.Stop {
  if against || (answers(it) is Some(_) && self.kept_back(it)) {
    self.within(unsure=Anew, tx => self.let_go(tx, it))
  }
}

///|
/// Whether the last of the answers that were done says the opposite of this one, which was done too.
async fn Desk::turned_since(
  self : Desk,
  it : @land.Received,
) -> Bool raise @run.Stop {
  guard answers(it) is Some((_, _, completed)) else { return false }
  let rows = self.glance(
    "SELECT \"cause\" FROM \{@names.kernel_table(Received)} WHERE \{self.same_key()} AND \"conclusion\" = 'done' ORDER BY \"at\" DESC, \"id\" DESC LIMIT 1",
    [Text(it.id), Text(it.id)],
  )
  rows is [row] && (row.get_at(0) == Some(Text("Completed"))) != completed
}

///|
/// What was done before something went wrong is done, and is told. The next round comes at once upon
/// what went wrong, and has nothing else to tell.
fn did_before(err : @run.Stop, did : Int32) -> @run.Round raise @run.Stop {
  if did == 0 || err is Outdated || @async.is_being_cancelled() {
    raise err
  }
  { did, more: true, next_at: None, }
}

///|
/// Does what has not ended, the earliest first, and the timers that come before it, until there is
/// none left or one of them has to be tried again later. Then nothing after it is done either.
async fn Desk::received_round(
  self : Desk,
  counts : Counts,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  counts.pay()
  let pass = Pass::new(Some(counts), now=(self.clock)())
  let mut did = 0
  while !halt.asked() {
    let next = self.first(pass, @int64.MAX_VALUE) catch {
      err => return did_before(err, did)
    }
    if next is Nothing {
      return { did, more: false, next_at: None, }
    }
    let heard = self.see_to(pass, next) catch {
      err => return did_before(err, did)
    }
    guard heard is Some(heard) else { continue }
    if heard is Waiting {
      return {
        did,
        more: false,
        next_at: Some((self.clock)() + self.patience().1),
      }
    }
    did += 1
  }
  { did, more: true, next_at: None, }
}
