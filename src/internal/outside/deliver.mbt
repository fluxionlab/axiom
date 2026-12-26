// Requests to other systems. That one is tried is written down and committed before it is sent, so
// that nobody ever takes for unsent what may have arrived. Every attempt goes under the same key,
// and by that the other side knows it again.

///|
/// How many requests one process has in hand at a time.
const AtOnce : Int32 = 8

///|
/// How long a request is taken for. Whoever has it is done with it before that.
const Taken : Int64 = 60_000

///|
/// A request somebody has in hand.
priv struct Lease {
  process : String
  host : @plan.RowKey
  /// One more each time somebody takes it. Who has a lower one has lost it.
  fence : Int64
}

///|
/// Who sends for a desk.
priv struct Sender {
  desk : Desk
  name : String
  handlers : Map[String, @code.Handler]
  /// Taken, and not sent yet.
  idle : Map[String, Lease]
  /// Milliseconds after which nothing is known of an attempt. Less than `Taken`.
  longest : Int32
  /// What went wrong with one while others were sent: the next round tells it.
  owed : Ref[@run.Stop?]
  /// Until when it has taken something last.
  until : Ref[Int64]
}

///|
fn Sender::new(
  desk : Desk,
  name : String,
  handlers : Array[@code.Handler],
  longest~ : Int32,
) -> Sender raise @run.Stop {
  let known : Map[String, @code.Handler] = Map([])
  for handler in handlers {
    let name = handler.process
    guard desk.program.process(name) is Some(process) else {
      raise Broken("there is a handler for \{name}, and no such process")
    }
    if known.contains(name) {
      raise Broken("there are two handlers for \{name}")
    }
    match (process.look_up, handler.look_up) {
      (Every(_), None) =>
        raise Broken("\{name} looks up, and its handler cannot")
      (Never(_), Some(_)) =>
        raise Broken("\{name} never looks up, and its handler would")
      _ => known[name] = handler
    }
  }
  for process in desk.program.processes {
    if !known.contains(process.name) {
      raise Broken("there is no handler for \{process.name}")
    }
  }
  {
    desk,
    name,
    handlers: known,
    idle: Map([]),
    longest,
    owed: Ref(None),
    until: Ref(0L),
  }
}

///|
fn Lease::key(self : Lease) -> String {
  request_key(self.process, self.host)
}

///|
/// The three parameters from `first` on that tell the request of a row.
fn Desk::request_of(self : Desk, first : Int32) -> String {
  let word = n => self.parameter(first + n, Text(0, 0))
  "\"process\" = \{word(0)} AND \"host_entity\" = \{word(1)} AND \"host_id\" = \{word(2)}"
}

///|
/// The parameters from `first` on that tell this one, and that it is still in the same hand.
fn Desk::this_one(self : Desk, first : Int32) -> String {
  "\{self.request_of(first)} AND \"fence\" = \{self.parameter(first + 3, Int)}"
}

///|
fn Lease::told(self : Lease) -> Array[@driver.SqlValue] {
  [
    Text(self.process),
    Text(self.host.entity),
    Text(self.host.id),
    Int(self.fence),
  ]
}

///|
/// Takes what is to be done now and nobody has in hand. Two that ask at once get different ones.
///
/// Of several that are due at the same moment nothing is promised about which is sent first, nor of any that
/// are taken together. Where one has to come after another, let what came of the first bring it about.
async fn Sender::take(self : Sender) -> Array[Lease] raise @run.Stop {
  let desk = self.desk
  if self.handlers.is_empty() {
    return []
  }
  let request = @names.kernel_table(Request)
  let now = (desk.clock)()
  // No other take of this name has the same: so it is found again where nobody knows whether it was written.
  let until = self.taken_until(now)
  let given = desk.given()
  let skip = if desk.driver.dialect() is Postgres {
    " FOR NO KEY UPDATE SKIP LOCKED"
  } else {
    ""
  }
  let rows = desk.alone(
    given,
    ours => {
      "UPDATE \{request} SET \"holder\" = \{given.word(self.name)}, \"until\" = \{given.whole(until)}, \"fence\" = \"fence\" + 1 WHERE (\"process\", \"host_entity\", \"host_id\") IN (SELECT \"process\", \"host_entity\", \"host_id\" FROM \{request} WHERE \{@land.under_way} AND \"next_at\" <= \{given.whole(now)} AND (\"until\" IS NULL OR \"until\" <= \{given.whole(now)}) AND \"process\" IN (\{self.known(given)}) AND \{ours} ORDER BY \"next_at\" LIMIT \{AtOnce}\{skip}) RETURNING \"process\", \"host_entity\", \"host_id\", \"fence\""
    },
    written=() => {
      let given = desk.given()
      desk.glance(
        "SELECT \"process\", \"host_entity\", \"host_id\", \"fence\" FROM \{request} WHERE \"holder\" = \{given.word(self.name)} AND \"until\" = \{given.whole(until)}",
        given.values,
      )
    },
  )
  rows.map(Lease::read)
}

///|
/// The processes there is a handler for.
fn Sender::known(self : Sender, given : Given) -> String {
  self.handlers.keys().map(name => given.word(name)).collect().join(", ")
}

///|
fn Lease::read(row : @driver.SqlRow) -> Lease raise @run.Stop {
  guard row.get_at(0) is Some(Text(process)) &&
    row.get_at(1) is Some(Text(entity)) &&
    row.get_at(2) is Some(Text(id)) &&
    row.get_at(3) is Some(Int(fence)) else {
    raise Broken("a request that is not whole")
  }
  { process, host: { entity, id, }, fence, }
}

///|
/// Until when what is taken now is taken: `Taken` from now, and a millisecond after the last where that
/// is as late, so that each take knows its own. A clock that has been put back does not count.
fn Sender::taken_until(self : Sender, now : Int64) -> Int64 {
  let last = self.until.val - (now + Taken)
  let until = if last >= 0L && last < 1000L {
    self.until.val + 1L
  } else {
    now + Taken
  }
  self.until.val = until
  until
}

///|
/// What there is to do about a request.
priv enum Next {
  /// Somebody else has it, or it is no longer wanted.
  Nothing
  Send(Int32, Json)
  LookUp
  /// Never sent, and never to be: what it was to say cannot be told any more, and why.
  Lost(String)
  /// No attempt is left, or no time.
  Exhausted
  /// Nothing before this moment.
  Later(Int64)
}

///|
/// Decides it, and writes down that it is sent before it is.
async fn Desk::next(
  self : Desk,
  lease : Lease,
  process : @plan.ProcessPlan,
) -> Next raise @run.Stop {
  let request = @names.kernel_table(Request)
  // What this one has written down that it sends, if it has committed and nobody knows. Whoever has the
  // request in hand is the only one who counts, so where the count stands there it was he.
  let mut wrote : (Int64, Json)? = None
  self.of_any_version(unsure=Anew, async fn(tx) {
    let hold = if tx.dialect() is Postgres { " FOR NO KEY UPDATE" } else { "" }
    let given = self.given()
    let which = self.lease_in(given, lease)
    let ours = self.while_ours(given)
    let rows = tx.query(
      "\{ours} SELECT \"step\", \"tries\", \"first_at\", \"content\", \"shape\" FROM \{request} WHERE \{which} AND \{@land.under_way} AND EXISTS (SELECT 1 FROM ours)\{hold}",
      given.values,
    )
    guard rows is [row] else {
      (self.current)(tx)
      return Nothing
    }
    guard row.get_at(0) is Some(Text(step)) &&
      row.get_at(1) is Some(Int(tries)) &&
      row.get_at(3) is Some(Text(content)) &&
      row.get_at(4) is Some(Text(shape)) else {
      raise @run.Broken("a request that is not whole")
    }
    let leave = async fn() {
      let _ = tx.execute(
        "UPDATE \{request} SET \"step\" = 'left', \"holder\" = NULL, \"until\" = NULL WHERE \{self.this_one(1)}",
        lease.told(),
      )
      Next::Nothing
    }
    let asks = process.look_up is Every(_)
    guard self.row(tx, lease.host) is Some(host) &&
      host.cells.get(process.column) is Some(Text(state)) else {
      return leave()
    }
    if state == process.unknown {
      return if asks { LookUp } else { leave() }
    }
    // The row has gone on before it was its turn.
    guard process.starts.contains(state) else { return leave() }
    if wrote is Some((count, content)) && count == tries {
      return Send(count.to_int(), content)
    }
    let now = (self.clock)()
    let end = match row.get_at(2) {
      Some(Int(first)) => first + process.within
      _ => now + process.within
    }
    if now >= end || (step != "accepted" && tries >= process.times.to_int64()) {
      return Exhausted
    }
    if step == "accepted" {
      return if asks { LookUp } else { Later(end) }
    }
    // It was put down by a version to which its items meant something else.
    let otherwise = !self.tables
      .request_otherwise(process.name, shape)
      .is_empty()
    let filled = if otherwise {
      Unsaid(ContentOtherwise)
    } else {
      self.filled(
        tx,
        process,
        host,
        self.tables.request_content(content),
        match row.get_at(2) {
          Some(Int(first)) => Some(first)
          _ => None
        },
      )
    }
    let content = match filled {
      All(content) => content
      Forgotten if tries == 0L => return Lost("content_erased")
      _ if tries > 0L && asks => return LookUp
      other => {
        // Nobody may say for the other side that it has failed, nor send something else.
        let kind = if other is Unsaid(why) { why } else { "content_erased" }
        @land.note(
          tx,
          self.tables,
          { kind, at: process.name, row: Some(lease.host), due: None, },
          at=now,
        )
        return leave()
      }
    }
    let _ = tx.execute(
      "UPDATE \{request} SET \"step\" = 'asked', \"tries\" = \"tries\" + 1, \"first_at\" = COALESCE(\"first_at\", \{self.parameter(1, Int)}) WHERE \{self.this_one(2)}",
      [Int(now), ..lease.told()],
    )
    wrote = Some((tries + 1L, content))
    Send((tries + 1L).to_int(), content)
  })
}

///|
/// Lets it out of the hand until then. Nothing happens where somebody else has it by now, or where
/// it was answered.
async fn Desk::put_back(
  self : Desk,
  lease : Lease,
  until : Int64,
  fault : String?,
) -> Unit raise @run.Stop {
  let given = self.given()
  let _ = self.alone(given, ours => {
    let fault = match fault {
      Some(s) => given.word(told_in(s, 200))
      None => "NULL"
    }
    "UPDATE \{@names.kernel_table(Request)} SET \"holder\" = NULL, \"until\" = NULL, \"next_at\" = \{given.whole(until)}, \"fault\" = \{fault} WHERE \{self.lease_in(given, lease)} AND \{@land.under_way} AND \{ours} RETURNING 1"
  })
}

///|
/// This one, still in the same hand.
fn Desk::lease_in(self : Desk, given : Given, lease : Lease) -> String {
  ignore(self)
  "\{given.request(lease.process, lease.host)} AND \"fence\" = \{given.whole(lease.fence)}"
}

///|
/// The request of a row.
fn Given::request(
  self : Given,
  process : String,
  host : @plan.RowKey,
) -> String {
  "\"process\" = \{self.word(process)} AND \"host_entity\" = \{self.word(host.entity)} AND \"host_id\" = \{self.word(host.id)}"
}

///|
/// It is not taken up any more. An answer may still come.
async fn Desk::left(self : Desk, lease : Lease) -> Unit raise @run.Stop {
  let given = self.given()
  let _ = self.alone(given, ours => {
    "UPDATE \{@names.kernel_table(Request)} SET \"step\" = 'left', \"holder\" = NULL, \"until\" = NULL WHERE \{self.lease_in(given, lease)} AND \{@land.under_way} AND \{ours} RETURNING 1"
  })
}

///|
/// The other side has it. When nobody asks for it, it has until the end of its time to answer.
///
/// Whoever has sent it has it in hand, and lets go of it; if somebody else has it by now, nothing is
/// changed. When it is told by itself, whoever has the request in hand keeps it.
async fn Desk::accepted(
  self : Desk,
  process : @plan.ProcessPlan,
  host : @plan.RowKey,
  lease : Lease?,
) -> Unit raise @run.Stop {
  let next = match process.look_up {
    Every(ms) => (self.clock)() + ms
    Never(_) => (self.clock)()
  }
  let given = self.given()
  let _ = self.alone(given, ours => {
    let next = given.whole(next)
    let (let_go, which) = match lease {
      Some(lease) =>
        (", \"holder\" = NULL, \"until\" = NULL", self.lease_in(given, lease))
      None => ("", given.request(process.name, host))
    }
    "UPDATE \{@names.kernel_table(Request)} SET \"step\" = 'accepted', \"next_at\" = \{next}, \"fault\" = NULL\{let_go} WHERE \{which} AND \{@land.under_way} AND \{ours} RETURNING 1"
  })
}

///|
/// Within the transaction in which the answer is kept: whoever has the request in hand has nothing
/// more to do.
async fn Desk::answered(
  self : Desk,
  tx : &@driver.TransactionConn,
  process : String,
  host : @plan.RowKey,
) -> Unit raise @driver.DriverError {
  let _ = tx.execute(
    "UPDATE \{@names.kernel_table(Request)} SET \"step\" = 'answered', \"holder\" = NULL, \"until\" = NULL, \"fault\" = NULL WHERE \"process\" = \{self.parameter(1, Text(0, 0))} AND \"host_entity\" = \{self.parameter(2, Text(0, 0))} AND \"host_id\" = \{self.parameter(3, Text(0, 0))} AND \{@land.under_way}",
    [Text(process), Text(host.entity), Text(host.id)],
  )
}

///|
/// Does what there is to do about one request.
async fn Sender::deliver(self : Sender, lease : Lease) -> Unit raise @run.Stop {
  let desk = self.desk
  guard desk.program.process(lease.process) is Some(process) &&
    self.handlers.get(lease.process) is Some(handler) else {
    raise Broken("nobody sends \{lease.process}")
  }
  let key = lease.key()
  let next = desk.next(lease, process)
  // From here on it may have been sent.
  self.idle.remove(key)
  let (reply, attempt) = match next {
    Nothing => return
    Later(at) => return desk.put_back(lease, at, None)
    Exhausted => return desk.unknown(lease, process)
    Lost(why) => (Ok(@code.Reply::Failed(code=why, message="")), None)
    Send(attempt, content) =>
      (
        self.asked(() => (handler.send)({ key, attempt, content, }), process),
        Some(attempt),
      )
    LookUp => {
      guard handler.look_up is Some(look_up) else {
        raise Broken("nobody looks up \{lease.process}")
      }
      (self.asked(() => look_up(key), process), None)
    }
  }
  let fault = match reply {
    Ok(Accepted) => return desk.accepted(process, lease.host, Some(lease))
    Ok(reply) =>
      try {
        let (_, new) = desk.receive_for(
          Answered(
            process=process.name,
            by={
              kind: System,
              name: "system",
              id: process.name,
              claims: [],
              layers: [],
              until: None,
            },
            key~,
            reply,
          ),
          Some(lease.host),
        )
        // With it the request was marked as answered.
        if new {
          return
        }
        None
      } catch {
        _ if @async.is_being_cancelled() => raise Broken("stopped")
        Outdated => raise Outdated
        Broken(why) | Again(why) => Some(why)
        Refused(why, ..) => Some(why.code)
      }
    Err(why) => Some(why)
  }
  // Where the answer was kept this changes nothing.
  let now = (desk.clock)()
  let at = match (attempt, process.look_up) {
    // The attempts lie evenly within their time; after the last nothing more is waited for.
    (Some(n), _) if n < process.times =>
      now + process.within / process.times.to_int64()
    (Some(_), _) => now
    (None, Every(ms)) => now + ms
    (None, Never(_)) => now + desk.patience().1
  }
  desk.put_back(lease, at, fault)
}

///|
/// What the other side says; or that nothing is known of it, and why. What the application raises may
/// quote anything, so only that it did is told.
async fn Sender::asked(
  self : Sender,
  ask : async () -> @code.Reply,
  process : @plan.ProcessPlan,
) -> Result[@code.Reply, String] raise @run.Stop {
  let reply = @async.with_timeout_opt(self.longest, ask) catch {
    _ if @async.is_being_cancelled() => raise Broken("stopped")
    err =>
      return Err(
        match @run.Stop::from(err, at="the handler of \{process.name}") {
          Broken(why) | Again(why) => why
          Refused(why, ..) => why.code
          Outdated => "outdated"
        },
      )
  }
  match reply {
    Some(reply) => Ok(reply)
    None => Err("the handler of \{process.name} took too long")
  }
}

///|
/// Nobody knows what became of it: the row goes where the process says, and from there it is asked
/// for by its key.
async fn Desk::unknown(
  self : Desk,
  lease : Lease,
  process : @plan.ProcessPlan,
) -> Unit raise @run.Stop {
  let trouble : @land.Trouble = {
    kind: "unknown_undone",
    at: process.name,
    row: Some(lease.host),
    due: None,
  }
  let _ = (self.dispatch)(
    Answered(
      received=None,
      process=process.name,
      host=lease.host,
      against=None,
      Unknown,
    ),
  ) catch {
    _ if @async.is_being_cancelled() => raise Broken("stopped")
    err => {
      let why = match self.stop(err) {
        Outdated => raise Outdated
        Refused(why, ..) => why.code
        Again(why) | Broken(why) => why
      }
      // The row cannot stay as if it were still under way, and nobody would notice. But where the connection
      // was lost it may have gone there all the same.
      self.within(async fn(tx) {
        let at = (self.clock)()
        if self.row(tx, lease.host) is Some(host) &&
          host.cells.get(process.column) is Some(Text(state)) &&
          process.starts.contains(state) {
          @land.note(tx, self.tables, trouble, at~)
        } else {
          @land.settle(tx, self.tables, trouble, why=None, at~)
        }
      })
      return self.put_back(lease, (self.clock)() + self.patience().1, Some(why))
    }
  }
  // Nobody comes back to this: from here on the row is no more what it was.
  self.within(unsure=Anew, tx => {
    @land.settle(tx, self.tables, trouble, why=None, at=(self.clock)())
  })
  match process.look_up {
    Every(ms) => self.put_back(lease, (self.clock)() + ms, None)
    Never(_) => self.left(lease)
  }
}

///|
async fn Sender::deliver_round(
  self : Sender,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  if halt.asked() {
    return { did: 0, more: true, next_at: None, }
  }
  if self.owed.val is Some(err) {
    self.owed.val = None
    raise err
  }
  let now = (self.desk.clock)()
  match self.next_request() {
    Some(at) if at <= now => ()
    next_at => return { did: 0, more: false, next_at, }
  }
  let leases = self.take()
  for lease in leases {
    self.idle[lease.key()] = lease
  }
  let did = Ref(0)
  let wrong : Ref[@run.Stop?] = Ref(None)
  @async.with_task_group(fn(group) {
    for lease in leases {
      group.spawn_bg(async fn() {
        if halt.asked() {
          return
        }
        self.deliver(lease) catch {
          err => {
            if @async.is_being_cancelled() {
              raise err
            }
            // The others go on: they have been sent.
            wrong.val = Some(err)
            return
          }
        }
        did.val += 1
      })
    }
  }) catch {
    err => raise self.desk.stop(err)
  }
  if wrong.val is Some(err) {
    let round = did_before(err, did.val)
    self.owed.val = Some(err)
    return round
  }
  {
    did: did.val,
    more: leases.length() == AtOnce,
    next_at: self.next_request(),
  }
}

///|
/// When there is something to do again, as far as is known now; no later than now where there is.
async fn Sender::next_request(self : Sender) -> Int64? raise @run.Stop {
  if self.handlers.is_empty() {
    return None
  }
  let desk = self.desk
  let given = desk.given()
  let rows = desk.glance(
    "SELECT \"fingerprint\", (SELECT MIN(CASE WHEN \"until\" > \"next_at\" THEN \"until\" ELSE \"next_at\" END) FROM \{@names.kernel_table(Request)} WHERE \{@land.under_way} AND \"process\" IN (\{self.known(given)})) FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1",
    given.values,
  )
  desk.ours(rows.get(0).bind(row => row.get_at(0)))
  match rows[0].get_at(1) {
    Some(Int(at)) => Some(at)
    _ => None
  }
}

///|
async fn Sender::give_back(self : Sender) -> Int32 raise @run.Stop {
  let desk = self.desk
  let idle = self.idle.values().collect()
  self.idle.clear()
  if idle.is_empty() {
    return 0
  }
  // At most as many as are taken at once.
  let given = desk.given()
  let these = idle.map(lease => "(\{desk.lease_in(given, lease)})").join(" OR ")
  desk.within(tx => {
    tx.execute(
      "UPDATE \{@names.kernel_table(Request)} SET \"holder\" = NULL, \"until\" = NULL WHERE \{these}",
      given.values,
    ).rows_affected.to_int()
  })
}
