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
  self.within(async fn(tx) {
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
    (id, kept)
  })
}

///|
/// The earliest that has not ended, received no later than this. It is certain that none earlier is
/// still being written down.
async fn Desk::first_open(
  self : Desk,
  until : Int64,
) -> @land.Received? raise @run.Stop {
  self.within(async fn(tx) {
    inbox_lock(tx, alone=true)
    @land.earliest_open(tx, self.tables, until~, but=[])
  })
}

///|
/// Does everything that comes before this one. False where one of them has not ended: then this one
/// has to wait.
async fn Desk::done_before(
  self : Desk,
  it : @land.Received,
  counts : Counts?,
) -> Bool raise @run.Stop {
  let mut last = ""
  while self.first_open(it.at) is Some(first) {
    if first.id == it.id {
      return true
    }
    if first.id == last {
      raise Broken("something received was done and is not concluded")
    }
    last = first.id
    if self.attempt(first, counts) is Waiting {
      return false
    }
  }
  // Somebody else has done it meanwhile.
  true
}

///|
/// How often each thing received has failed in this process, and when that counted last. It is lost
/// with the process, and what the process was doing when it ended is counted in the database.
priv struct Counts {
  of : Map[String, (Int32, Int64)]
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
  if count >= patience.0 {
    self.of.remove(id)
    return true
  }
  self.of[id] = (count, at)
  false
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
/// the count stays. `next_at` is when an attempt counts again.
///
/// It is given up only when the last attempt that counted is long past. Until then somebody may
/// still be at it.
async fn Desk::begin(self : Desk, id : String) -> Turn raise @run.Stop {
  let (tries, apart) = self.patience()
  let received = @names.kernel_table(Received)
  self.within(async fn(tx) {
    let now = (self.clock)()
    let counted = tx.query(
      "UPDATE \{received} SET \"tries\" = \"tries\" + 1, \"next_at\" = \{self.parameter(1, Int)} WHERE \"id\" = \{self.parameter(2, Text(0, 0))} AND \"conclusion\" IS NULL AND \"next_at\" <= \{self.parameter(3, Int)} RETURNING \"tries\"",
      [Int(now + apart), Text(id), Int(now)],
    )
    if counted is [row] {
      guard row.get_at(0) is Some(Int(count)) else {
        raise @run.Broken("a count that is none")
      }
      return if count > tries.to_int64() { TooOften } else { Go }
    }
    let rows = tx.query(
      "SELECT \"conclusion\" FROM \{received} WHERE \"id\" = \{self.parameter(1, Text(0, 0))}",
      [Text(id)],
    )
    if rows is [row] && row.get_at(0) is Some(Null) {
      Go
    } else {
      Ended
    }
  })
}

///|
/// This attempt came to its end, be it a bad one: the process is still there. False where somebody
/// has concluded it meanwhile.
async fn Desk::came_back(self : Desk, id : String) -> Bool raise @run.Stop {
  let done = self.within(tx => {
    tx.execute(
      "UPDATE \{@names.kernel_table(Received)} SET \"tries\" = 0 WHERE \"id\" = \{self.parameter(1, Text(0, 0))} AND \"conclusion\" IS NULL",
      [Text(id)],
    )
  })
  done.rows_affected > 0L
}

///|
/// Concludes it where the dispatch could not. False where somebody has concluded it meanwhile.
async fn Desk::conclude(
  self : Desk,
  id : String,
  conclusion : @land.Conclusion,
) -> Bool raise @run.Stop {
  self.within(async fn(tx) {
    guard self.ending(tx, id) is Some(None) else { return false }
    @land.conclude(tx, self.tables, id, conclusion, at=(self.clock)())
    true
  })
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
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = NULL, \"reason\" = NULL, \"status\" = NULL, \"concluded_at\" = NULL, \"tries\" = 0, \"next_at\" = 0 WHERE \"id\" = \{self.parameter(1, Text(0, 0))} AND \"conclusion\" IN (\{ended})",
    [Text(id)],
  )
}

///|
/// Somebody has chosen this one of all that was told under its key. Only one of them can be done, so
/// the one that counted until now is put with those that differ. None where this one may be tried.
async fn Desk::choose(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> @plan.RefusalPlan? raise @driver.DriverError {
  let received = @names.kernel_table(Received)
  let hold = if tx.dialect() is Postgres {
    " ORDER BY \"id\" FOR NO KEY UPDATE"
  } else {
    ""
  }
  let same_key = "(\"id\" = \{self.parameter(1, Text(0, 0))} OR (\"name\", \"their_key\") = (SELECT \"name\", \"their_key\" FROM \{received} WHERE \"id\" = \{self.parameter(2, Text(0, 0))}))"
  let rows = tx.query(
    "SELECT \"id\", \"conclusion\" FROM \{received} WHERE \{same_key}\{hold}",
    [Text(id), Text(id)],
  )
  let mut mine : @driver.SqlValue? = None
  let mut done = false
  let mut open = false
  for row in rows {
    let ending = row.get_at(1)
    if row.get_at(0) == Some(Text(id)) {
      mine = ending
    } else if ending is Some(Null) {
      open = true
    }
    if ending is Some(Text("done")) {
      done = true
    }
  }
  match mine {
    None => return Some(not_found)
    Some(Text("closed")) => return Some(already_closed)
    _ if done => return Some(already_done)
    Some(Null) => return None
    // It may be done at this very moment. Whoever wants this one closes that one first.
    _ if open => return Some(still_tried)
    _ => ()
  }
  let _ = tx.execute(
    "UPDATE \{received} SET \"conclusion\" = 'differs', \"reason\" = NULL, \"status\" = NULL WHERE \{same_key} AND \"id\" <> \{self.parameter(3, Text(0, 0))} AND \"conclusion\" IN ('refused', 'gave_up')",
    [Text(id), Text(id), Text(id)],
  )
  self.open_again(tx, id, "'refused', 'gave_up', 'differs'")
  None
}

///|
/// Does what has not ended, the earliest first, until there is none left or one of them has to be
/// tried again later. Then nothing after it is done either.
async fn Desk::received_round(
  self : Desk,
  counts : Counts,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  let mut did = 0
  let mut last = ""
  while !halt.asked() {
    guard self.first_open(@int64.MAX_VALUE) is Some(first) else {
      return { did, more: false, next_at: None, }
    }
    if first.id == last {
      raise Broken("something received was done and is not concluded")
    }
    last = first.id
    if self.attempt(first, Some(counts)) is Waiting {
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
