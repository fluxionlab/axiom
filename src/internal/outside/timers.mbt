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
/// What comes first. That it is tried is on record by then.
priv enum First {
  Fact(@land.Received, Begun)
  /// False where the process has ended in the middle of it too often.
  Timer(Due, Bool)
  Nothing
}

///|
/// How many rows are read at first: mostly one of the first goes off.
const Page : Int32 = 200

///|
/// And after that, where none of those does.
const Further : Int32 = 1000

///|
/// The rows for which this timer can go off for a moment no later than `until`, but for those somebody has
/// been told of: these wait for him, or he has decided that they do not go off.
fn Desk::falls(
  self : Desk,
  given : Given,
  timer : @plan.TimerPlan,
  until : Int64,
) -> String raise @run.Stop {
  let at = "t.\{@names.column(timer.at)}"
  "\{@names.table(timer.entity)} t WHERE \{self.tables.waits(timer.name, "t")} AND \{at} <= \{given.whole(until)} AND NOT EXISTS (SELECT 1 FROM \{@names.kernel_table(Trouble)} x WHERE x.\"at\" = \{given.word(timer.name)} AND x.\"row_entity\" = \{given.word(timer.entity)} AND x.\"row_id\" = t.\"id\" AND x.\"kind\" <> '\{Trying}' AND x.\"due\" = CAST(\{at} AS TEXT))"
}

///|
/// A row a timer may go off for: the place of the timer in the program, the moment, the row.
priv struct May {
  nr : Int32
  at : Int64
  id : String
}

///|
/// The line of all that is to be done, asked with one statement however many timers there are: the earliest
/// that was received no later than `until` and has not ended, and a page of the rows timers may go off for, the
/// earliest first and after `last`. `only_before`: of those only what comes before the one received.
async fn Desk::in_line(
  self : Desk,
  tx : &@driver.TransactionConn,
  pass : Pass,
  until : Int64,
  last : May?,
  only_before~ : Bool,
) -> ((String, Int64)?, Array[May]) {
  let given = self.given()
  let size = page_after(last)
  let first = "WITH fact AS (\{earliest(pass, given, until)})"
  let all = []
  for i, timer in self.program.timers {
    let at = "t.\{@names.column(timer.at)}"
    let falls = self.falls(given, timer, until)
    let before = if only_before {
      " AND \{at} < (SELECT \"at\" FROM fact)"
    } else {
      ""
    }
    let after = match last {
      Some(last) if i > last.nr => " AND \{at} >= \{given.whole(last.at)}"
      Some(last) if i < last.nr => " AND \{at} > \{given.whole(last.at)}"
      Some(last) =>
        " AND (\{at} > \{given.whole(last.at)} OR (\{at} = \{given.whole(last.at)} AND t.\"id\" > \{given.word(last.id)}))"
      None => ""
    }
    all.push(
      "SELECT * FROM (SELECT \{i} AS \"nr\", \{at} AS \"at\", t.\"id\" AS \"id\" FROM \{falls}\{before}\{after} ORDER BY \{at}, t.\"id\" LIMIT \{size}) t\{i}",
    )
  }
  let timers = if all.is_empty() {
    ""
  } else {
    " UNION ALL SELECT * FROM (SELECT * FROM (\{all.join(" UNION ALL ")}) every_one ORDER BY \"at\", \"nr\", \"id\" LIMIT \{size}) a_page"
  }
  let rows = tx.query(
    "\{first} SELECT -2 AS \"nr\", 0 AS \"at\", \"fingerprint\" AS \"id\" FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1 UNION ALL SELECT -1, \"at\", \"id\" FROM fact\{timers}",
    given.values,
  )
  let mut ours : @driver.SqlValue? = None
  let mut fact = None
  let page = []
  for row in rows {
    guard row.get_at(0) is Some(Int(nr)) &&
      row.get_at(1) is Some(Int(at)) &&
      row.get_at(2) is Some(Text(id)) else {
      raise @run.Broken("a timer without its moment")
    }
    match nr {
      -2L => ours = Some(Text(id))
      -1L => fact = Some((id, at))
      _ => page.push(May::{ nr: nr.to_int(), at, id, })
    }
  }
  self.ours(ours)
  // Nobody has said that the order of a part is that of the whole.
  page.sort_by((a, b) => (a.at, a.nr).compare((b.at, b.nr)))
  (fact, page)
}

///|
/// The statement for what comes first of all that was received no later than `until` and has not ended: its id,
/// and the moment in whose place it is done. Where others were told by the key of the earliest before it was
/// and have not ended either, that is the first of these, whatever its own moment is.
fn earliest(pass : Pass, given : Given, until : Int64) -> String {
  let open = () => {
    "FROM \{@names.kernel_table(Received)} r WHERE r.\"conclusion\" IS NULL\{pass.but_for(given)}"
  }
  // The values are given in the order in which they stand here.
  let head = "SELECT r.\"id\" \{open()} AND r.\"name\" = e.\"name\" AND r.\"their_key\" = e.\"their_key\" ORDER BY r.\"nr\" LIMIT 1"
  let first = "SELECT r.\"id\", r.\"name\", r.\"their_key\", r.\"at\" \{open()} AND r.\"at\" <= \{given.whole(until)} ORDER BY r.\"at\", r.\"id\" LIMIT 1"
  "SELECT COALESCE((\{head}), e.\"id\") AS \"id\", e.\"at\" AS \"at\" FROM (\{first}) e"
}

///|
fn page_after(last : May?) -> Int32 {
  if last is None {
    Page
  } else {
    Further
  }
}

///|
fn Pass::but_for(self : Pass, given : Given) -> String {
  if self.but.is_empty() {
    ""
  } else {
    " AND r.\"id\" NOT IN (\{self.but.map(id => given.word(id)).join(", ")})"
  }
}

///|
/// Which of these rows a timer goes off for by all of its condition, the rows as they are now. Whatever the
/// condition goes by is read for all of one entity at once.
async fn Desk::going_off(
  self : Desk,
  tx : &@driver.TransactionConn,
  page : Array[May],
) -> Array[Bool] {
  let wanted : Array[@plan.RowKey] = page.map(may => {
    entity: self.program.timers[may.nr].entity,
    id: may.id,
  })
  let there : Map[@plan.RowKey, @plan.Stored?] = Map([])
  self.fetch_rows(tx, wanted, there)
  let sights : Array[Sight?] = page.mapi((i, may) => {
    match there.get(wanted[i]) {
      Some(Some(row)) if row.cells.get(self.program.timers[may.nr].at) ==
        Some(Int(may.at)) => Some(self.sight(row, read=there))
      _ => None
    }
  })
  // One step farther each time, until nobody has farther to go.
  for ;; {
    let next = []
    for i, may in page {
      if sights[i] is Some(sight) {
        sight.next_ones(self.program.timers[may.nr].while_, next)
      }
    }
    let next = next.filter(key => !there.contains(key))
    guard next is [_, ..] else { break }
    self.fetch_rows(tx, next, there)
  }
  let out = []
  for i, may in page {
    out.push(
      match sights[i] {
        Some(sight) => {
          let timer = self.program.timers[may.nr]
          sight.fetch(tx, timer.while_)
          // What cannot be told here is asked where it is done, as everything is once more.
          @eval.holds(timer.while_, sight) catch {
            _ => true
          }
        }
        // It has moved on since.
        None => false
      },
    )
  }
  out
}

///|
/// Reads these rows, those of one entity with one statement.
async fn Desk::fetch_rows(
  self : Desk,
  tx : &@driver.TransactionConn,
  keys : Array[@plan.RowKey],
  into : Map[@plan.RowKey, @plan.Stored?],
) -> Unit {
  let by_entity : Map[String, Array[String]] = Map([])
  for key in keys {
    if !into.contains(key) {
      into[key] = None
      by_entity.get_or_init(key.entity, () => []).push(key.id)
    }
  }
  for entity, ids in by_entity {
    let given = self.given()
    let sql = "SELECT \{self.tables.columns(entity, "t")} FROM \{@names.table(entity)} t WHERE t.\"id\" IN (\{ids.map(id => given.word(id)).join(", ")})"
    for row in tx.query(sql, given.values) {
      let row = self.tables.read(entity, row)
      into[row.key] = Some(row)
    }
  }
}

///|
/// What stands before timers.
priv struct Clear {
  /// The earliest that was received and has not ended yet, and when: it comes before each timer of that
  /// moment or a later one.
  open : (String, Int64)?
  /// For each of them, whether somebody has to see to something first that was received before the moment and
  /// names the row.
  held : Array[Bool]
}

///|
/// What was received no later than its moment comes first. When that could not be done, only the
/// rows it names wait for somebody to see to it.
///
/// All is asked in one statement: something may go from the one to the other at any time, and would be missed
/// in between. Whoever asks has the lock of the inbox alone.
///
/// `dues`: the earliest first, and not empty. `seen`: what was received and is read already.
async fn Desk::clear(
  self : Desk,
  tx : &@driver.TransactionConn,
  dues : Array[Due],
  pass : Pass,
  seen : Map[String, @land.Received?],
) -> Clear {
  let received = @names.kernel_table(Received)
  let trouble = @names.kernel_table(Trouble)
  // Nobody looks at what is left over: then nothing can wait for that.
  let minded = self.program.unfinished is Some({ who: Some(_), .. })
  let latest = dues[dues.length() - 1].at
  let given = self.given()
  let these = () => {
    dues
    .map(due => "(\{given.word(due.host.entity)}, \{given.word(due.host.id)})")
    .join(", ")
  }
  let open = "SELECT o.\"id\", o.\"at\", 1, '', '' FROM (\{earliest(pass, given, latest)}) o"
  let left = if minded {
    // An old letter once more, or a change of mind: nobody knows yet what holds for this row.
    " UNION ALL SELECT r.\"id\", r.\"at\", 0, COALESCE(r.\"host_entity\", ''), COALESCE(r.\"host_id\", '') FROM \{received} r WHERE r.\"conclusion\" IN ('refused', 'gave_up', 'differs') AND r.\"at\" <= \{given.whole(latest)} AND (r.\"host_id\" IS NULL OR (r.\"host_entity\", r.\"host_id\") IN (\{self.pairs(these())})) AND (r.\"conclusion\" <> 'refused' OR r.\"reason\" IN ('\{earlier_not_done.code}', '\{told_otherwise.code}') OR EXISTS (SELECT 1 FROM \{trouble} x WHERE x.\"closed_at\" IS NULL AND x.\"kind\" = 'turned_undone' AND x.\"at\" = r.\"name\" AND x.\"row_entity\" = r.\"host_entity\" AND x.\"row_id\" = r.\"host_id\")) UNION ALL SELECT '', y.\"since\", 0, y.\"row_entity\", y.\"row_id\" FROM \{trouble} y WHERE y.\"closed_at\" IS NULL AND y.\"kind\" = 'turned_again' AND (y.\"row_entity\", y.\"row_id\") IN (\{self.pairs(these())}) AND y.\"since\" <= \{given.whole(latest)}"
  } else {
    ""
  }
  let rows = tx.query("\{open}\{left}", given.values)
  // For each row the earliest that names it.
  let since : Map[@plan.RowKey, Int64] = Map([])
  let reports = []
  let mut first = None
  for row in rows {
    guard row.get_at(0) is Some(Text(id)) &&
      row.get_at(1) is Some(Int(at)) &&
      row.get_at(2) is Some(Int(open)) &&
      row.get_at(3) is Some(Text(entity)) &&
      row.get_at(4) is Some(Text(host)) else {
      raise @run.Broken("something received that is not whole")
    }
    if open == 1L {
      first = Some((id, at))
    } else if host == "" {
      reports.push(id)
    } else {
      let key : @plan.RowKey = { entity, id: host, }
      since[key] = match since.get(key) {
        Some(before) if before < at => before
        _ => at
      }
    }
  }
  // A report names its rows in what it says.
  let telling = []
  if minded {
    let all = [..reports, ..pass.but]
    let new = []
    for id in all {
      if !seen.contains(id) {
        seen[id] = None
        new.push(id)
      }
    }
    for id, it in @land.received_all(tx, self.tables, new) {
      seen[id] = Some(it)
    }
    for id in all {
      if seen.get(id) is Some(Some(it)) {
        telling.push(it)
      }
    }
  }
  {
    open: first,
    held: dues.map(due => {
      (since.get(due.host) is Some(at) && at <= due.at) ||
      telling.iter().any(it => it.at <= due.at && self.names(it, due.host))
    }),
  }
}

///|
/// Several pairs, for `IN`: SQLite takes them only as rows of a table.
fn Desk::pairs(self : Desk, all : String) -> String {
  if self.driver.dialect() is Postgres {
    all
  } else {
    "VALUES \{all}"
  }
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
/// What comes first of all that is to be done up to then, and that it is being tried, in one transaction: a
/// timer comes before what was received after its moment, and what was received at the very moment of a timer
/// before it. Timers whose moment is there and that wait for somebody are passed over.
///
/// `only_before`: it is asked what comes first of what was received, and of the timers only those before that.
/// Else it is asked for the timers, and what was received only counts where it comes before one of them.
/// `mine`: this process has put that one down itself just now.
async fn Desk::front(
  self : Desk,
  pass : Pass,
  until : Int64,
  mine : @land.Received?,
  only_before~ : Bool,
) -> First raise @run.Stop {
  // Done again it counts nothing twice: what was counted just now is not counted once more.
  self.of_any_version(unsure=Anew, async fn(tx) {
    if tx.dialect() is Postgres {
      let _ = tx.query(
        "SELECT \{@land.current_lock}, \{inbox_words(alone=true)}",
        [],
      )
    }
    let received = async fn(id : String) {
      if id == pass.last {
        raise @run.Broken("something was done and is not marked as done")
      }
      let (it, mine) = match mine {
        Some(it) if it.id == id => (it, true)
        _ => {
          guard @land.received(tx, self.tables, id) is Some(it) else {
            raise @run.Broken("something received is gone")
          }
          (it, false)
        }
      }
      First::Fact(it, self.begun(tx, it, mine~))
    }
    let seen : Map[String, @land.Received?] = Map([])
    let mut last : May? = None
    for ;; {
      let (fact, page) = self.in_line(tx, pass, until, last, only_before~)
      let new = page.filter(may => !pass.skip.contains(self.due_of(may).key()))
      let goes = self.going_off(tx, new)
      let dues = []
      let mut before = None
      for i, may in new {
        let due = self.due_of(may)
        if !goes[i] {
          pass.skip[due.key()] = ()
        } else if fact is Some((id, at)) && at <= may.at {
          before = Some(id)
          break
        } else {
          dues.push(due)
        }
      }
      if !dues.is_empty() {
        let clear = self.clear(tx, dues, pass, seen)
        for i, due in dues {
          if clear.open is Some((id, at)) && at <= due.at {
            return received(id)
          }
          if clear.held[i] {
            pass.skip[due.key()] = ()
            continue
          }
          if due.key() == pass.last {
            raise @run.Broken("something was done and is not marked as done")
          }
          return Timer(due, self.begin_due(tx, due))
        }
      }
      if before is Some(id) {
        return received(id)
      }
      if page.length() == page_after(last) {
        last = page.last()
        continue
      }
      return match fact {
        Some((id, _)) if only_before => received(id)
        _ => Nothing
      }
    }
  })
}

///|
fn Desk::due_of(self : Desk, may : May) -> Due {
  let timer = self.program.timers[may.nr]
  {
    timer: timer.name,
    host: { entity: timer.entity, id: may.id, },
    at: may.at,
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
  self.front(pass, until, None, only_before=false)
}

///|
/// What comes first of all that was received up to then and of the timers before that.
async fn Desk::first(
  self : Desk,
  pass : Pass,
  until : Int64,
  mine : @land.Received?,
) -> First raise @run.Stop {
  self.front(pass, until, mine, only_before=true)
}

///|
/// Does it. `Waiting` exactly where it has not ended: then nothing after it may be done.
async fn Desk::do_next(
  self : Desk,
  pass : Pass,
  first : First,
) -> Heard raise @run.Stop {
  match first {
    Fact(it, begun) => {
      pass.last = it.id
      let heard = self.attempt(it, pass.counts, begun)
      // Where it has not ended, whoever waits tries it himself.
      if self.line is Some(line) &&
        !(heard is Waiting) &&
        line.waiting.contains(it.id) {
        line.waiting[it.id] = Some(heard)
      }
      heard
    }
    Timer(due, may) => {
      pass.last = due.key()
      self.fire(due, pass, may)
    }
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
      if first is Fact(_, _) {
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
async fn Desk::begin_due(
  self : Desk,
  tx : &@driver.TransactionConn,
  due : Due,
) -> Bool {
  let (tries, apart) = self.patience()
  let trouble = @names.kernel_table(Trouble)
  let now = (self.clock)()
  let given = self.given()
  let sql = "INSERT INTO \{trouble} (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\", \"since\", \"closed_at\", \"why\") VALUES ('\{Trying}', \{given.word(due.timer)}, \{given.word(due.host.entity)}, \{given.word(due.host.id)}, \{given.word(due.at.to_string())}, \{given.whole(now)}, \{given.whole(now)}, '1') ON CONFLICT (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\") DO UPDATE SET \"since\" = excluded.\"since\", \"closed_at\" = excluded.\"closed_at\", \"why\" = CAST(CAST(\{trouble}.\"why\" AS BIGINT) + 1 AS TEXT) WHERE \{trouble}.\"since\" <= \{given.whole(now - apart)} RETURNING \"why\""
  let counted = tx.query(sql, given.values)
  let rows = if counted.is_empty() {
    // It was counted just now. Beyond that number whoever has counted gives it up.
    let given = self.given()
    let sql = "SELECT \"why\" FROM \{trouble} WHERE \"kind\" = '\{Trying}' AND \"at\" = \{given.word(due.timer)} AND \"row_entity\" = \{given.word(due.host.entity)} AND \"row_id\" = \{given.word(due.host.id)} AND \"due\" = \{given.word(due.at.to_string())}"
    tx.query(sql, given.values)
  } else {
    counted
  }
  guard rows is [row] else { return true }
  guard row.get_at(0) is Some(Text(count)) else {
    raise @run.Broken("a count that is none")
  }
  @string.parse_int64(count) <= tries.to_int64()
}

///|
/// This attempt came to its end, be it a bad one: the process is still there. What has come of it is
/// not less so where this cannot be written: the count stays there and does no harm, as a moment that
/// is over does not come again.
async fn Desk::due_came_back(self : Desk, due : Due) -> Unit raise @run.Stop {
  let given = self.given()
  let _ = self.alone(given, ours => {
    "DELETE FROM \{@names.kernel_table(Trouble)} WHERE \"kind\" = '\{Trying}' AND \"at\" = \{given.word(due.timer)} AND \"row_entity\" = \{given.word(due.host.entity)} AND \"row_id\" = \{given.word(due.host.id)} AND \{ours} RETURNING 1"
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
  may : Bool,
) -> Heard raise @run.Stop {
  let key = due.key()
  if !may {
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
    let given = self.given()
    let sql = "SELECT 1 FROM \{self.falls(given, timer, due.at)} AND t.\"id\" = \{given.word(due.host.id)} AND t.\{@names.column(timer.at)} = \{given.whole(due.at)}"
    let rows = tx.query(sql, given.values)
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
  if halt.asked() {
    return { did: 0, more: true, next_at: None, }
  }
  let (any, soonest) = self.soonest()
  if !any {
    return { did: 0, more: false, next_at: soonest, }
  }
  let pass = Pass::new(Some(counts), now=(self.clock)())
  let mut did = 0
  while !halt.asked() {
    let seen = self.one_at_a_time(() => {
      let next = self.next_due(pass, (self.clock)())
      if next is Nothing {
        None
      } else {
        Some(self.see_to(pass, next))
      }
    }) catch {
      err => return did_before(err, did)
    }
    guard seen is Some(heard) else {
      return { did, more: false, next_at: self.soonest().1, }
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
/// Whether a moment may have come that nobody has seen to, and when the next one comes: one statement for all
/// timers. Each has its own index, and is asked by it.
async fn Desk::soonest(self : Desk) -> (Bool, Int64?) raise @run.Stop {
  if self.program.timers.is_empty() {
    return (false, None)
  }
  let now = (self.clock)()
  let given = self.given()
  let all = []
  for timer in self.program.timers {
    let at = "t.\{@names.column(timer.at)}"
    let next = "SELECT min(\{at}) FROM \{@names.table(timer.entity)} t WHERE \{self.tables.waits(timer.name, "t")} AND \{at} > \{given.whole(now)}"
    all.push(
      "SELECT (\{next}) AS \"next\", CASE WHEN EXISTS (SELECT 1 FROM \{self.falls(given, timer, now)}) THEN 1 ELSE 0 END AS \"due\"",
    )
  }
  let rows = self.glance(
    "SELECT \"fingerprint\", found.\"due\", found.\"next\" FROM \{@names.kernel_table(Engine)} CROSS JOIN (SELECT min(\"next\") AS \"next\", max(\"due\") AS \"due\" FROM (\{all.join(" UNION ALL ")}) every_one) found WHERE \"current\" = 1",
    given.values,
  )
  self.ours(rows.get(0).bind(row => row.get_at(0)))
  (
    rows[0].get_at(1) is Some(Int(1L)),
    match rows[0].get_at(2) {
      Some(Int(at)) => Some(at)
      _ => None
    },
  )
}

///|
/// Those whose moment is long past and that nobody has been told of. Nobody runs them, or something
/// stands before them, or the process ends each time it does one.
async fn Desk::overdue(
  self : Desk,
  tx : &@driver.TransactionConn,
) -> Array[Due] {
  let given = self.given()
  let all = []
  for i, timer in self.program.timers {
    let falls = self.falls(given, timer, (self.clock)() - TooLong)
    all.push(
      "SELECT \{i}, t.\{@names.column(timer.at)}, t.\"id\" FROM \{falls}",
    )
  }
  guard all is [_, ..] else { return [] }
  let page = []
  for row in tx.query(all.join(" UNION ALL "), given.values) {
    if (row.get_at(0), row.get_at(1), row.get_at(2))
      is (Some(Int(nr)), Some(Int(at)), Some(Text(id))) {
      page.push(May::{ nr: nr.to_int(), at, id, })
    }
  }
  let out = []
  for some in page.chunks(500) {
    let some = some.to_owned()
    let goes = self.going_off(tx, some)
    for i, may in some {
      if goes[i] {
        out.push(self.due_of(may))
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
      Timer(first, may) if first.key() == due.key() =>
        return self.fire(due, pass, may)
      next => if self.do_next(pass, next) is Waiting { return Waiting }
    }
  }
}
