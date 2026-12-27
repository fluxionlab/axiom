// What was received and has not ended yet: in which order it is done, and how often it is tried.
//
// Whatever is received is written down before anything is done about it, so that it is not lost
// where doing it fails. From then on it stands in the way of whatever was received after it, until
// it has ended: a later fact of the same thing would otherwise be done as if the earlier had never
// been.
//
// Which comes first goes by the moment at which each was received. But of what was told by one key that is no
// guide, as two processes may have taken it whose clocks differ: that is done in the order in which it was put
// down, all of it in the place of the one with the earliest moment.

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
    let _ = tx.query("SELECT \{inbox_words(alone~)}", [])
  }
}

///|
fn inbox_words(alone~ : Bool) -> String {
  let kind = if alone { "" } else { "_shared" }
  "pg_advisory_xact_lock\{kind}(\{Inbox}, (SELECT oid FROM pg_namespace WHERE nspname = current_schema())::int)"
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
) -> (String, @land.Kept, @land.Received?) raise @run.Stop {
  // Told a second time it is found by their key.
  self.of_any_version(unsure=Anew, async fn(tx) {
    let owners = match (cause, host) {
      (Completed(process), Some(host)) => self.owners(tx, process, host, cells)
      _ => []
    }
    let cells = self.but_of_the_erased(tx, owners, cells)
    if tx.dialect() is Postgres {
      let (lock, of) = @land.key_told_lock(cause, their_key)
      let _ = tx.query("SELECT \{inbox_words(alone=false)}, \{lock}", of)
    }
    let id = (self.new_id)()
    let it : @land.Received = {
      id,
      cause,
      host,
      their_key: Some(their_key),
      at: (self.clock)(),
      by: [{ kind: by.name, id: by.id, }],
      cells,
    }
    let kept = @land.keep(tx, self.tables, it, alone=true)
    // What is somebody's may have been left out as it was put down.
    let it = if kept is New && !self.has_personal(cause) {
      Some(it)
    } else {
      None
    }
    guard cause is (Completed(process) | Failed(process)) && host is Some(host) else {
      return (id, kept, it)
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
        return (id, New, None)
      }
      _ => ()
    }
    (id, kept, it)
  })
}

///|
/// Whether something of what is told may be somebody's. The other side writes the message of a failure, and
/// may write anybody's name there.
fn Desk::has_personal(self : Desk, cause : @plan.RootKey) -> Bool {
  let items = match cause {
    Asked(name) => self.program.ask(name).map(a => a.items)
    Completed(name) => self.program.process(name).map(p => p.receipt)
    _ => None
  }
  match items {
    Some(items) => items.iter().any(i => i.ty.hides())
    None => true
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
async fn Desk::begin(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> Turn {
  let (tries, apart) = self.patience()
  let received = @names.kernel_table(Received)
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
}

///|
/// An attempt that is on record, and what it comes after.
priv struct Begun {
  turn : Turn
  /// It was put down by a version to which its items meant something else.
  otherwise : Bool
  before : Before
}

///|
/// `mine`: this process has put it down itself just now.
async fn Desk::begun(
  self : Desk,
  tx : &@driver.TransactionConn,
  it : @land.Received,
  mine~ : Bool,
) -> Begun {
  let turn = self.begin(tx, it.id)
  guard turn is Go else { return { turn, otherwise: false, before: Nothing, } }
  if !mine && !@land.told_otherwise(tx, self.tables, it.id).is_empty() {
    return { turn, otherwise: true, before: Nothing, }
  }
  { turn, otherwise: false, before: self.before(tx, it), }
}

///|
/// This attempt came to its end, be it a bad one: the process is still there. False where somebody
/// has concluded it meanwhile.
async fn Desk::came_back(self : Desk, id : String) -> Bool raise @run.Stop {
  let given = self.given()
  let done = self.alone(given, ours => {
    "UPDATE \{@names.kernel_table(Received)} SET \"tries\" = 0 WHERE \"id\" = \{given.word(id)} AND \"conclusion\" IS NULL AND \{ours} RETURNING 1"
  })
  !done.is_empty()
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
    // Whoever is erased is held before what was received, here as there.
    if conclusion is (Refused(_) | Differs) && self.has_personal(it.cause) {
      let told = match (it.cause, it.host) {
        (Completed(process), Some(host)) =>
          Map::from_iter(
            self
            .owners(tx, process, host, it.cells)
            .iter()
            .map(one => (one.0.name, one.1)),
          )
        _ => Map([])
      }
      @land.whose_now(tx, self.tables, it, told)
    }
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
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = NULL, \"reason\" = NULL, \"concluded_at\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \"id\" = \{self.parameter(1, Text(0, 0))} AND \"conclusion\" IN (\{ended})",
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
    "SELECT \"id\", \"cause\", \"conclusion\" FROM \{received} WHERE \{self.same_key()} ORDER BY \"nr\"\{hold}",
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
    "UPDATE \{received} SET \"conclusion\" = 'differs', \"reason\" = NULL WHERE \{self.same_key()} AND \"id\" <> \{self.parameter(3, Text(0, 0))} AND \"cause\" = \{self.parameter(4, Text(0, 0))} AND \"conclusion\" IN ('refused', 'gave_up')",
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
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = NULL, \"reason\" = NULL, \"concluded_at\" = NULL, \"tries\" = 0, \"counted_at\" = NULL WHERE \{self.same_key()} AND \"conclusion\" = 'refused' AND \"reason\" = '\{earlier_not_done.code}'",
    [Text(it.id), Text(it.id)],
  ) catch {
    err => raise self.stop(err)
  }
}

///|
/// Whether something waits for `let_go`. Mostly nothing does, and then nothing is written. Where the
/// connection is lost it may be so: nobody asks again.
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
    "SELECT \"cause\" FROM \{@names.kernel_table(Received)} WHERE \{self.same_key()} AND \"conclusion\" = 'done' ORDER BY \"nr\" DESC LIMIT 1",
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
  if halt.asked() {
    return { did: 0, more: true, next_at: None, }
  }
  if !self.any_open() {
    return { did: 0, more: false, next_at: None, }
  }
  let pass = Pass::new(Some(counts), now=(self.clock)())
  let mut did = 0
  while !halt.asked() {
    let seen = self.one_at_a_time(() => {
      let next = self.first(pass, @int64.MAX_VALUE, None)
      if next is Nothing {
        None
      } else {
        Some(self.see_to(pass, next))
      }
    }) catch {
      err => return did_before(err, did)
    }
    guard seen is Some(heard) else {
      return { did, more: false, next_at: None, }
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

///|
/// Whether there is anything at all that has not ended. What is being put down at this moment is seen the next
/// time, and whoever puts it down does it himself.
async fn Desk::any_open(self : Desk) -> Bool raise @run.Stop {
  let rows = self.glance(
    "SELECT \"fingerprint\", CASE WHEN EXISTS (SELECT 1 FROM \{@names.kernel_table(Received)} WHERE \"conclusion\" IS NULL) THEN 1 ELSE 0 END FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1",
    [],
  )
  self.ours(rows.get(0).bind(row => row.get_at(0)))
  rows[0].get_at(1) is Some(Int(1L))
}
