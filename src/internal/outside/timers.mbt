// What falls due: when, in which order with what was received, and what becomes of it where it
// cannot be done.
//
// There is no list of what is to fall due. The moment stands in a column of the row, and beside it
// the moment the timer has gone off for; whoever writes the row writes that. So nothing can be
// forgotten, and nothing goes off for a moment that is no longer there.

///|
/// A timer whose moment has come for one row.
priv struct Due {
  timer : String
  host : @plan.RowKey
  at : Int64
}

///|
fn Due::trouble(self : Due, kind : String) -> @land.Trouble {
  { kind, at: self.timer, row: Some(self.host), due: Some(self.at), }
}

///|
fn Due::key(self : Due) -> String {
  trouble_id(self.trouble("due"))
}

///|
/// One time that somebody goes through what is to be done.
priv struct Pass {
  /// Where failures are counted. None for whoever only wants his own done: how often he asks says
  /// nothing.
  counts : Counts?
  /// The timers that are not to be looked at again this time.
  skip : Map[String, Unit]
  /// Nor what was received and is here.
  but : Array[String]
  /// What was done last. If it comes first once more, it is not marked as done, and would be done
  /// for ever.
  mut last : String
}

///|
fn Pass::new(counts : Counts?, now~ : Int64) -> Pass {
  let skip = Map([])
  let but = []
  if counts is Some(counts) {
    for id, until in counts.aside {
      if until > now {
        skip[id] = ()
        but.push(id)
      }
    }
  }
  { counts, skip, but, last: "", }
}

///|
/// What comes first.
priv enum First {
  Fact(@land.Received)
  Timer(Due)
  Nothing
}

///|
/// How many rows are read at a time.
const Page : Int32 = 50

///|
/// The rows for which this timer can go off for a moment no later than the first parameter, but for
/// those somebody has been told of: these wait for him, or he has decided that they do not go off.
fn Desk::falls(self : Desk, timer : @plan.TimerPlan) -> String raise @run.Stop {
  let at = "t.\{@names.column(timer.at)}"
  "\{@names.table(timer.entity)} t WHERE \{self.tables.waits(timer.name, "t")} AND \{at} <= \{self.parameter(1, Int)} AND NOT EXISTS (SELECT 1 FROM \{@names.kernel_table(Trouble)} x WHERE x.\"at\" = \{self.parameter(2, Text(0, 0))} AND x.\"row_entity\" = \{self.parameter(3, Text(0, 0))} AND x.\"row_id\" = t.\"id\" AND x.\"kind\" <> '\{Trying}' AND x.\"due\" = CAST(\{at} AS TEXT))"
}

///|
/// The earliest for which this timer goes off now.
async fn Desk::first_of(
  self : Desk,
  tx : &@driver.TransactionConn,
  timer : @plan.TimerPlan,
  until : Int64,
  pass : Pass,
) -> Due? {
  let at = "t.\{@names.column(timer.at)}"
  let from = "SELECT \{self.tables.columns(timer.entity, "t")} FROM \{self.falls(timer)}"
  let order = "ORDER BY \{at}, t.\"id\" LIMIT \{Page}"
  let known : Array[@driver.SqlValue] = [
    Int(until),
    Text(timer.name),
    Text(timer.entity),
  ]
  let mut rows = tx.query("\{from} \{order}", known)
  while !rows.is_empty() {
    let mut last : Due? = None
    for row in rows {
      let row = self.tables.read(timer.entity, row)
      guard row.cells.get(timer.at) is Some(Int(at)) else {
        raise @run.Broken("a timer without its moment")
      }
      let due : Due = { timer: timer.name, host: row.key, at, }
      last = Some(due)
      if pass.skip.contains(due.key()) {
        continue
      }
      if self.goes_off(tx, timer, row) {
        return Some(due)
      }
      pass.skip[due.key()] = ()
    }
    guard last is Some(last) && rows.length() == Page else { break }
    rows = tx.query(
      "\{from} AND (\{at} > \{self.parameter(4, Int)} OR (\{at} = \{self.parameter(5, Int)} AND t.\"id\" > \{self.parameter(6, Text(0, 0))})) \{order}",
      [..known, Int(last.at), Int(last.at), Text(last.host.id)],
    )
  }
  None
}

///|
/// Whether all of `while_` holds. What cannot be told here is asked where it is done, as everything
/// is once more.
async fn Desk::goes_off(
  self : Desk,
  tx : &@driver.TransactionConn,
  timer : @plan.TimerPlan,
  row : @plan.Stored,
) -> Bool {
  let eyes : Sight = {
    desk: self,
    host: row,
    there: Map([]),
    now: (self.clock)(),
  }
  eyes.fetch(tx, timer.while_)
  @eval.holds(timer.while_, eyes) catch {
    _ => true
  }
}

///|
/// What stands before a timer.
priv enum Clear {
  Free
  /// Somebody has to see to something first that was received before the moment and names the row.
  Held
  /// Received no later than the moment, and not ended yet.
  After(@land.Received)
}

///|
/// What was received no later than its moment comes first. When that could not be done, only the
/// rows it names wait for somebody to see to it.
///
/// Both are asked in one statement: something may go from the one to the other at any time, and
/// would be missed in between.
async fn Desk::clear(
  self : Desk,
  due : Due,
  but : Array[String],
) -> Clear raise @run.Stop {
  let received = @names.kernel_table(Received)
  let trouble = @names.kernel_table(Trouble)
  let word = (n : Int32) => self.parameter(n, Text(0, 0))
  // Nobody looks at what is left over: then nothing can wait for that.
  let minded = self.program.unfinished is Some({ who: Some(_), .. })
  self.within(async fn(tx) {
    inbox_lock(tx, alone=true)
    let without = if but.is_empty() {
      ""
    } else {
      let marks = but.mapi((i, _) => self.parameter(5 + i, Text(0, 0)))
      " AND \"id\" NOT IN (\{marks.join(", ")})"
    }
    let rows = tx.query(
      "SELECT o.\"id\", 1 FROM (SELECT \"id\" FROM \{received} WHERE \"conclusion\" IS NULL AND \"at\" <= \{self.parameter(1, Int)}\{without} ORDER BY \"at\", \"id\" LIMIT 1) o UNION ALL SELECT r.\"id\", 0 FROM \{received} r WHERE r.\"conclusion\" IN ('refused', 'gave_up', 'differs') AND r.\"at\" <= \{self.parameter(2, Int)} AND (r.\"host_id\" IS NULL OR (r.\"host_entity\" = \{word(3)} AND r.\"host_id\" = \{word(4)})) AND (r.\"conclusion\" <> 'refused' OR r.\"reason\" IN ('\{earlier_not_done.code}', '\{told_otherwise.code}') OR EXISTS (SELECT 1 FROM \{trouble} x WHERE x.\"closed_at\" IS NULL AND x.\"kind\" = 'turned_undone' AND x.\"at\" = r.\"name\" AND x.\"row_entity\" = r.\"host_entity\" AND x.\"row_id\" = r.\"host_id\"))",
      [
        Int(due.at),
        Int(due.at),
        Text(due.host.entity),
        Text(due.host.id),
        ..but.map(id => @driver.SqlValue::Text(id)),
      ],
    )
    let left = []
    for row in rows {
      guard row.get_at(0) is Some(Text(id)) && row.get_at(1) is Some(Int(open)) else {
        raise @run.Broken("something received that is not whole")
      }
      guard @land.received(tx, self.tables, id) is Some(it) else { continue }
      if open == 1L {
        return After(it)
      }
      left.push(it)
    }
    guard minded else { return Free }
    for id in but {
      if @land.received(tx, self.tables, id) is Some(it) && it.at <= due.at {
        left.push(it)
      }
    }
    if left.iter().any(it => self.names(it, due.host)) {
      return Held
    }
    // An old letter once more, or a change of mind: nobody knows yet what holds for this row.
    let turned = tx.query(
      "SELECT 1 FROM \{trouble} WHERE \"closed_at\" IS NULL AND \"kind\" = 'turned_again' AND \"row_entity\" = \{word(1)} AND \"row_id\" = \{word(2)} AND \"since\" <= \{self.parameter(3, Int)} LIMIT 1",
      [Text(due.host.entity), Text(due.host.id), Int(due.at)],
    )
    if turned.is_empty() {
      Free
    } else {
      Held
    }
  })
}

///|
/// Whether it is about this row: the answer to its request, or a report that has its id in it.
fn Desk::names(self : Desk, it : @land.Received, row : @plan.RowKey) -> Bool {
  if it.host is Some(host) {
    return host == row
  }
  guard it.cause is Asked(interaction) &&
    self.program.ask(interaction) is Some(ask) else {
    return false
  }
  named_in(ask.items, it.cells, row)
}

///|
fn named_in(
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
  row : @plan.RowKey,
) -> Bool {
  items
  .iter()
  .any(item => {
    match cells.get(item.name) {
      Some(value) => named_by(item, value, row)
      None => false
    }
  })
}

///|
fn named_by(
  item : @plan.ItemPlan,
  value : @plan.Value,
  row : @plan.RowKey,
) -> Bool {
  match value {
    Many(all) => all.iter().any(v => named_by(item, v, row))
    One(cells) if item.ty.innermost() is Record(record) =>
      named_in(record.items, cells, row)
    // What a column is to become.
    One(cells) => cells.values().any(v => named_by(item, v, row))
    Text(id) => item.ty.points_to() == Some(row.entity) && id == row.id
    _ => false
  }
}

///|
/// The earliest timer that goes off for a moment no later than this and waits for nobody; or what
/// was received before it and has not ended.
async fn Desk::next_due(
  self : Desk,
  pass : Pass,
  until : Int64,
) -> First raise @run.Stop {
  for ;; {
    let first = self.within(async fn(tx) {
      let mut first : Due? = None
      for timer in self.program.timers {
        if self.first_of(tx, timer, until, pass) is Some(due) &&
          (first is None || (first is Some(other) && due.at < other.at)) {
          first = Some(due)
        }
      }
      first
    })
    guard first is Some(due) else { return Nothing }
    match self.clear(due, pass.but) {
      Free => return Timer(due)
      After(it) => return Fact(it)
      Held => pass.skip[due.key()] = ()
    }
  }
}

///|
/// What comes first of all that was received up to then and of the timers before that. What was
/// received at the very moment of a timer comes before it.
async fn Desk::first(
  self : Desk,
  pass : Pass,
  until : Int64,
) -> First raise @run.Stop {
  guard self.first_open(until, pass.but) is Some(fact) else { return Nothing }
  match self.next_due(pass, fact.at - 1L) {
    Nothing => Fact(fact)
    earlier => earlier
  }
}

///|
/// Does it. `Waiting` exactly where it has not ended: then nothing after it may be done.
async fn Desk::do_next(
  self : Desk,
  pass : Pass,
  first : First,
) -> Heard raise @run.Stop {
  let id = match first {
    Fact(it) => it.id
    Timer(due) => due.key()
    Nothing => return Done(nothing_done)
  }
  if id == pass.last {
    raise Broken("something was done and is not marked as done")
  }
  pass.last = id
  match first {
    Fact(it) => self.attempt(it, pass.counts)
    Timer(due) => self.fire(due, pass)
    Nothing => Done(nothing_done)
  }
}

///|
/// Does it in a round. None where it went wrong so often, and somebody could not even be told of it,
/// that it is put aside for a while: it does not stop what comes after it.
async fn Desk::see_to(
  self : Desk,
  pass : Pass,
  first : First,
) -> Heard? raise @run.Stop {
  let heard = self.do_next(pass, first) catch {
    Broken(_) as err if !@async.is_being_cancelled() => {
      let now = (self.clock)()
      guard pass.counts is Some(counts) else { raise err }
      let id = pass.last
      guard counts.aside.contains(id) || counts.failed(id, now, self.patience()) else {
        raise err
      }
      counts.aside[id] = now + self.patience().1
      counts.owed.val = Some(err)
      pass.skip[id] = ()
      if first is Fact(_) {
        pass.but.push(id)
      }
      return None
    }
    err => raise err
  }
  Some(heard)
}

///|
/// Under this word stands how often somebody has begun with a timer and was cut off, and when that was
/// counted last. It is no trouble, and nobody is told of it.
const Trying = "trying"

///|
/// Writes down that it is being tried, and commits that, as `begin` does for what was received: if the
/// process ends in the middle of it, the count stays. False where that has happened too often.
async fn Desk::begin_due(self : Desk, due : Due) -> Bool raise @run.Stop {
  let (tries, apart) = self.patience()
  let trouble = @names.kernel_table(Trouble)
  let word = (n : Int32) => self.parameter(n, Text(0, 0))
  let whole = (n : Int32) => self.parameter(n, Int)
  self.within(unsure=Anew, async fn(tx) {
    let now = (self.clock)()
    let counted = tx.query(
      "INSERT INTO \{trouble} (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\", \"since\", \"closed_at\", \"why\") VALUES ('\{Trying}', \{word(1)}, \{word(2)}, \{word(3)}, \{word(4)}, \{whole(5)}, \{whole(6)}, '1') ON CONFLICT (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\") DO UPDATE SET \"since\" = excluded.\"since\", \"closed_at\" = excluded.\"closed_at\", \"why\" = CAST(CAST(\{trouble}.\"why\" AS BIGINT) + 1 AS TEXT) WHERE \{trouble}.\"since\" <= \{whole(7)} RETURNING \"why\"",
      [
        Text(due.timer),
        Text(due.host.entity),
        Text(due.host.id),
        Text(due.at.to_string()),
        Int(now),
        Int(now),
        Int(now - apart),
      ],
    )
    let rows = if counted.is_empty() {
      // It was counted just now. Beyond that number whoever has counted gives it up.
      tx.query(
        "SELECT \"why\" FROM \{trouble} WHERE \"kind\" = '\{Trying}' AND \"at\" = \{word(1)} AND \"row_entity\" = \{word(2)} AND \"row_id\" = \{word(3)} AND \"due\" = \{word(4)}",
        [
          Text(due.timer),
          Text(due.host.entity),
          Text(due.host.id),
          Text(due.at.to_string()),
        ],
      )
    } else {
      counted
    }
    guard rows is [row] else { return true }
    guard row.get_at(0) is Some(Text(count)) else {
      raise @run.Broken("a count that is none")
    }
    @string.parse_int64(count) <= tries.to_int64()
  })
}

///|
/// This attempt came to its end, be it a bad one: the process is still there. What has come of it is
/// not less so where this cannot be written: the count stays there and does no harm, as a moment that
/// is over does not come again.
async fn Desk::due_came_back(self : Desk, due : Due) -> Unit raise @run.Stop {
  let _ = self.within(unsure=Anew, tx => {
    tx.execute(
      "DELETE FROM \{@names.kernel_table(Trouble)} WHERE \"kind\" = '\{Trying}' AND \"at\" = \{self.parameter(1, Text(0, 0))} AND \"row_entity\" = \{self.parameter(2, Text(0, 0))} AND \"row_id\" = \{self.parameter(3, Text(0, 0))}",
      [Text(due.timer), Text(due.host.entity), Text(due.host.id)],
    )
  }) catch {
    _ if @async.is_being_cancelled() => raise Broken("stopped")
    _ => return
  }
}

///|
/// Dispatches it. Where a rule refuses, or it has failed too often, somebody is told, and nothing
/// waits for it any more.
async fn Desk::fire(
  self : Desk,
  due : Due,
  pass : Pass,
) -> Heard raise @run.Stop {
  let key = due.key()
  if !self.begin_due(due) {
    self.undone(due, "gave_up")
    self.due_came_back(due)
    return Refused(for_review)
  }
  let outcome = (self.dispatch)(Due(timer=due.timer, host=due.host, at=due.at)) catch {
    _ if @async.is_being_cancelled() => raise Broken("stopped")
    err => {
      self.due_came_back(due)
      match self.stop(err) {
        Refused(why, ..) => {
          self.undone(due, why.code)
          return Refused(why)
        }
        Outdated => raise Outdated
        // The database had no time for it: it was not tried.
        Again(_) => return Waiting
        Broken(_) => {
          if pass.counts is Some(counts) &&
            counts.failed(key, (self.clock)(), self.patience()) {
            self.undone(due, "gave_up")
            counts.over(key)
            return Refused(for_review)
          }
          return Waiting
        }
      }
    }
  }
  self.due_came_back(due)
  if pass.counts is Some(counts) {
    counts.over(key)
  }
  // Somebody else was faster, or the row has gone on. That is no trouble: it is as if it had never
  // been due.
  if outcome.nowhere {
    pass.skip[key] = ()
    pass.last = ""
  }
  Done(outcome)
}

///|
/// Somebody is told of it, unless it went off or was called off meanwhile.
async fn Desk::undone(
  self : Desk,
  due : Due,
  why : String,
) -> Unit raise @run.Stop {
  guard self.program.timer(due.timer) is Some(timer) else { return }
  self.within(async fn(tx) {
    let rows = tx.query(
      "SELECT 1 FROM \{self.falls(timer)} AND t.\"id\" = \{self.parameter(4, Text(0, 0))} AND t.\{@names.column(timer.at)} = \{self.parameter(5, Int)}",
      [
        Int(due.at),
        Text(timer.name),
        Text(timer.entity),
        Text(due.host.id),
        Int(due.at),
      ],
    )
    if !rows.is_empty() {
      @land.note(tx, self.tables, due.trouble(why), at=(self.clock)())
    }
  })
}

///|
/// Does the timers whose moment has come, until there is none left or one has to be tried again
/// later.
async fn Desk::due_round(
  self : Desk,
  counts : Counts,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  counts.pay()
  let pass = Pass::new(Some(counts), now=(self.clock)())
  let mut did = 0
  while !halt.asked() {
    let next = self.next_due(pass, (self.clock)()) catch {
      err => return did_before(err, did)
    }
    if next is Nothing {
      return { did, more: false, next_at: self.soonest(), }
    }
    let heard = self.see_to(pass, next) catch {
      err => return did_before(err, did)
    }
    guard heard is Some(heard) else { continue }
    match heard {
      Waiting =>
        return {
          did,
          more: false,
          next_at: Some((self.clock)() + self.patience().1),
        }
      Done({ nowhere: true, .. }) => ()
      _ => did += 1
    }
  }
  { did, more: true, next_at: None, }
}

///|
/// When the next moment comes.
async fn Desk::soonest(self : Desk) -> Int64? raise @run.Stop {
  let now = (self.clock)()
  self.within(async fn(tx) {
    let mut soonest : Int64? = None
    for timer in self.program.timers {
      let at = "t.\{@names.column(timer.at)}"
      let rows = tx.query(
        "SELECT min(\{at}) FROM \{@names.table(timer.entity)} t WHERE \{self.tables.waits(timer.name, "t")} AND \{at} > \{self.parameter(1, Int)}",
        [Int(now)],
      )
      if rows is [row] &&
        row.get_at(0) is Some(Int(at)) &&
        (soonest is None || (soonest is Some(other) && at < other)) {
        soonest = Some(at)
      }
    }
    soonest
  })
}

///|
/// Those whose moment is long past and that nobody has been told of. Nobody runs them, or something
/// stands before them, or the process ends each time it does one.
async fn Desk::overdue(
  self : Desk,
  tx : &@driver.TransactionConn,
) -> Array[Due] {
  let out = []
  for timer in self.program.timers {
    let rows = tx.query(
      "SELECT \{self.tables.columns(timer.entity, "t")} FROM \{self.falls(timer)}",
      [Int((self.clock)() - TooLong), Text(timer.name), Text(timer.entity)],
    )
    for row in rows {
      let row = self.tables.read(timer.entity, row)
      if row.cells.get(timer.at) is Some(Int(at)) &&
        self.goes_off(tx, timer, row) {
        out.push(Due::{ timer: timer.name, host: row.key, at, })
      }
    }
  }
  out
}

///|
/// Once more, by somebody's wish: it stands among those that are due again, at its moment, and what
/// comes before it is done first.
async fn Desk::fire_again(
  self : Desk,
  trouble : @land.Trouble,
) -> Heard raise @run.Stop {
  guard trouble is { at: timer, row: Some(host), due: Some(at), .. } else {
    return Refused(already_done)
  }
  let due : Due = { timer, host, at, }
  let gone = self.within(unsure=LookFirst, tx => {
    tx.execute(
      "DELETE FROM \{@names.kernel_table(Trouble)} WHERE \"at\" = \{self.parameter(1, Text(0, 0))} AND \"row_entity\" = \{self.parameter(2, Text(0, 0))} AND \"row_id\" = \{self.parameter(3, Text(0, 0))} AND \"due\" = \{self.parameter(4, Text(0, 0))} AND \"closed_at\" IS NULL",
      [Text(timer), Text(host.entity), Text(host.id), Text(at.to_string())],
    )
  })
  if gone.rows_affected == 0L {
    return Refused(already_closed)
  }
  let pass = Pass::new(None, now=(self.clock)())
  for ;; {
    match self.next_due(pass, at) {
      Nothing =>
        // It waits for somebody to see to something else; or it is no longer due.
        return if pass.skip.contains(due.key()) {
          Waiting
        } else {
          Done({ ..nothing_done, nowhere: true, })
        }
      Timer(first) if first.key() == due.key() => return self.fire(due, pass)
      next => if self.do_next(pass, next) is Waiting { return Waiting }
    }
  }
}
