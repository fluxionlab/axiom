///|
/// It is kept, and somebody has to look at it.
let for_review : @plan.RefusalPlan = { code: "kept_for_review", status: 409, }

///|
let already_closed : @plan.RefusalPlan = {
  code: "already_closed",
  status: 409,
}

///|
let already_done : @plan.RefusalPlan = { code: "already_done", status: 409, }

///|
/// Another telling of the same thing has not ended yet.
let kept_waiting : @plan.RefusalPlan = { code: "kept_waiting", status: 202, }

///|
/// Why an answer is left: the one before it has not been done, and this one says the opposite. Only
/// who looks through what is left reads it; the other side is told that it is kept.
let earlier_not_done : @plan.RefusalPlan = {
  code: "earlier_not_done",
  status: 409,
}

///|
let nothing_done : @run.Outcome = {
  event: None,
  result: None,
  given: Map([]),
  born: [],
  replayed: false,
  nowhere: false,
}

///|
/// 1.50 was kept as 150, and is not to be done as that.
let told_otherwise : @plan.RefusalPlan = {
  code: "told_otherwise",
  status: 409,
}

///|
let not_found : @plan.RefusalPlan = { code: "not_found", status: 404, }

///|
async fn Desk::receive(self : Desk, told : Told) -> Heard raise @run.Stop {
  self.receive_for(told, None).0
}

///|
/// `sent_for`: the row a request was sent for, where this process has just sent it itself. Tells as well
/// whether it was put down as something new: then the request is marked as answered.
async fn Desk::receive_for(
  self : Desk,
  told : Told,
  sent_for : @plan.RowKey?,
) -> (Heard, Bool) raise @run.Stop {
  // The application may still have it in hand and change it while it is being written down.
  let told = match told {
    Reported(interaction~, by~, cells~) =>
      Reported(interaction~, by~, cells=copied(cells))
    Answered(process~, by~, key~, Completed(cells)) =>
      Answered(process~, by~, key~, Completed(copied(cells)))
    other => other
  }
  let (cause, host, their_key, by, cells) = match told {
    Reported(interaction~, by~, cells~) => {
      // What need not be given and is not, and what is given as nothing, is one telling.
      let cells = match self.program.ask(interaction) {
        Some(ask) => @given.filled(ask.items, cells)
        None => cells
      }
      (
        @plan.RootKey::Asked(interaction),
        None,
        self.report_key(interaction, cells),
        by,
        cells,
      )
    }
    Answered(process~, by~, key~, reply) => {
      let host = match sent_for {
        Some(_) => sent_for
        None => self.host_of(process, key)
      }
      guard host is Some(host) else { return (Refused(not_found), false) }
      match reply {
        Completed(cells) => {
          let cells = match self.program.process(process) {
            Some(plan) => @given.filled(plan.receipt, cells)
            None => cells
          }
          (@plan.RootKey::Completed(process), Some(host), key, by, cells)
        }
        Failed(code~, message~) => {
          let cells : @plan.Cells = {
            "code": Text(told_in(code, 100)),
            "message": Text(told_in(message, 2000)),
          }
          (Failed(process), Some(host), key, by, cells)
        }
        Accepted => {
          guard self.program.process(process) is Some(p) else {
            return (Refused(not_found), false)
          }
          self.accepted(p, host, None)
          return (Done(nothing_done), false)
        }
      }
    }
  }
  if cause is Completed(process) && host is Some(host) {
    self.is_a_receipt(process, host, cells)
  }
  let (id, kept, it) = self.keep(cause, host, their_key, by, cells)
  let heard = self.kept(id, kept, it) catch {
    // It is on record, and the version that has taken over does it.
    Outdated => Waiting
    err => raise err
  }
  (heard, kept is New)
}

///|
fn copied(cells : @plan.Cells) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  for name, value in cells {
    out[name] = copied_value(value)
  }
  out
}

///|
fn copied_value(value : @plan.Value) -> @plan.Value {
  match value {
    Many(all) => Many(all.map(copied_value))
    One(cells) => One(copied(cells))
    Floats(all) => Floats(all.copy())
    other => other
  }
}

///|
/// What is to be done about it, now that it is on record.
async fn Desk::kept(
  self : Desk,
  id : String,
  kept : @land.Kept,
  it : @land.Received?,
) -> Heard raise @run.Stop {
  let id = match kept {
    New => id
    Same(id, None) => id
    Same(id, Some(Done)) => {
      let it = self.look(id)
      // Nobody can tell whether it is an old letter once more or the other side has changed its mind
      // again.
      if self.turned_since(it) && answers(it) is Some((process, host, _)) {
        self.within(async fn(tx) {
          // A timer of this row waits from now on.
          inbox_lock(tx, alone=false)
          @land.note(
            tx,
            self.tables,
            { kind: "turned_again", at: process, row: Some(host), due: None, },
            at=(self.clock)(),
          )
        })
        return Refused(for_review)
      }
      return self.told_again(id)
    }
    // It may go through this time: the other side does not send it again for nothing.
    Same(id, Some(Refused(_) | GaveUp)) => {
      self.within(tx => self.reopen(tx, id))
      id
    }
    Same(_, Some(Closed(_))) => return Refused(already_closed)
    Same(_, Some(Differs)) | Other(_) => return Refused(for_review)
  }
  self.in_turn(id, it)
}

///|
/// The words of the other side, so that a database takes them. They are not to be compared with
/// anything, and nothing hangs on the end of a long one.
fn told_in(text : String, most : Int32) -> String {
  let out = StringBuilder()
  let mut n = 0
  for c in @text.without_half_pairs(text) {
    if n == most {
      break
    }
    if c != '\u{0}' {
      out.write_char(c)
      n += 1
    }
  }
  out.to_string()
}

///|
/// An answer that is not as it was declared says nothing for certain. It is not taken for one, and
/// somebody is told.
async fn Desk::is_a_receipt(
  self : Desk,
  process : String,
  host : @plan.RowKey,
  cells : @plan.Cells,
) -> Unit raise @run.Stop {
  guard self.program.process(process) is Some(plan) else { return }
  let mut wrong = cells
    .keys()
    .find_first(name => !plan.receipt.iter().any(i => i.name == name))
  for item in plan.receipt {
    if !(cells.get(item.name) is Some(value) && is_of(item.ty, value)) {
      wrong = Some(item.name)
    }
  }
  if wrong is Some(name) {
    self.within(unsure=Anew, tx => {
      @land.note(
        tx,
        self.tables,
        { kind: "bad_answer", at: process, row: Some(host), due: None, },
        at=(self.clock)(),
      )
    })
    raise Broken(
      "the answer to \{process} is not as declared: \{@text.quoted(told_in(name, 100))}",
    )
  }
}

///|
/// Whether it is a value of this type at all, and one that can be kept. Its bounds are asked where
/// it is done.
fn is_of(ty : @plan.TypePlan, value : @plan.Value) -> Bool {
  match (ty, value) {
    (Opt(_), Null) => true
    (Opt(ty) | Secret(ty) | Personal(ty, _) | NotPersonal(ty, _), v) =>
      is_of(ty, v)
    (Int | Time | Span | Date | Decimal(_, _), Int(_)) | (Bool, Bool(_)) => true
    (OneOf(all), Text(s)) => all.contains(s)
    (Text(_, _) | Blob | Id(_) | Points(_, _) | Zone, Text(s)) =>
      !(@text.has_half_pair(s) || s.contains("\u{0}"))
    // One that is nested too deep to be read again counts as none.
    (Json, Text(s)) =>
      !(@text.has_half_pair(s) || s.contains("\u{0}")) &&
      (try @text.parse_json(s) catch {
        _ => false
      } noraise {
        _ => true
      })
    (Vector(n), Floats(all)) => all.length() == n
    (List(ty), Many(all)) => all.all(v => is_of(ty, v))
    (Record(record), One(cells)) =>
      cells.length() == record.items.length() &&
      record.items.all(i => cells.get(i.name) is Some(v) && is_of(i.ty, v))
    _ => false
  }
}

///|
/// Does what comes before it, then it: what was received earlier, and the timers whose moment came before it
/// was received. Where one of them does not end, this one has to wait.
///
/// `it`: as this process has put it down just now.
async fn Desk::in_turn(
  self : Desk,
  id : String,
  it : @land.Received?,
) -> Heard raise @run.Stop {
  let line = self.line
  // The same may be told twice at once.
  if line is Some(line) && !line.waiting.contains(id) {
    line.waiting[id] = None
  }
  defer (if line is Some(line) { line.waiting.remove(id) })
  self.one_at_a_time(async fn() -> Heard raise @run.Stop {
    // It was the earliest, and whoever was at it before has done it.
    if line is Some(line) && line.waiting.get(id) is Some(Some(heard)) {
      return heard
    }
    let at = match it {
      Some(it) => it.at
      None => self.look(id).at
    }
    let pass = Pass::new(None, now=(self.clock)())
    for ;; {
      let next = self.first(pass, at, it)
      match next {
        Fact(first, _) if first.id == id => return self.do_next(pass, next)
        // Somebody else has done it meanwhile.
        Nothing => return self.told_again(id)
        _ => if self.do_next(pass, next) is Waiting { return Waiting }
      }
    }
  })
}

///|
async fn Desk::look(self : Desk, id : String) -> @land.Received raise @run.Stop {
  match self.within(tx => @land.received(tx, self.tables, id)) {
    Some(it) => it
    None => raise Broken("something received is gone")
  }
}

///|
/// What an answer comes after.
priv enum Before {
  /// Nothing the application has heard.
  Nothing
  /// One that was done. Whether this one takes it back is told where the row is held.
  Against(String)
  /// One that says the same in other words, and was not done either.
  Alike
  /// One that has not been done, and somebody has to see to it first.
  Unheard
  /// One that is still to be done.
  Coming
}

///|
async fn Desk::before(
  self : Desk,
  tx : &@driver.TransactionConn,
  it : @land.Received,
) -> Before raise @run.Stop {
  guard answers(it) is Some((process, host, completed)) else { return Nothing }
  match @land.standing(tx, self.tables, process~, host~, before=it.id) {
    None => Nothing
    Some({ conclusion: Some(Done), received, .. }) => Against(received)
    Some({ conclusion: None, .. }) => Coming
    Some({ completed: said, .. }) =>
      if said == completed {
        Alike
      } else {
        Unheard
      }
  }
}

///|
/// Does one thing that was received, and sees to it that it ends. It is `Waiting` exactly when it
/// has not.
async fn Desk::attempt(
  self : Desk,
  it : @land.Received,
  counts : Counts?,
  begun : Begun,
) -> Heard raise @run.Stop {
  match begun.turn {
    Go => ()
    TooOften => return self.end(it, GaveUp, for_review)
    Ended => return self.told_again(it.id)
  }
  if begun.otherwise {
    return self.end(it, Refused(told_otherwise), told_otherwise)
  }
  // Somebody may have been erased since it was put down.
  let it = match (it.cause, it.host) {
    (Completed(process), Some(host)) if self.has_owners(process) =>
      {
        ..it,
        cells: self.within(tx => {
          let owners = self.owners(tx, process, host, it.cells)
          self.but_of_the_erased(tx, owners, it.cells)
        }),
      }
    _ => it
  }
  let mut looked : String? = None
  for i in 0..<Attempts {
    let before = if i == 0 {
      begun.before
    } else {
      self.within(tx => self.before(tx, it))
    }
    let against = match before {
      Nothing => None
      Against(id) => Some(id)
      Alike => return self.end(it, Differs, for_review)
      Unheard => return self.end(it, Refused(earlier_not_done), for_review)
      Coming => break
    }
    let outcome = (self.dispatch)(self.cause_of(it, against)) catch {
      _ if @async.is_being_cancelled() => raise Broken("stopped")
      err =>
        match self.stop(err) {
          Refused(why, ..) => return self.end(it, Refused(why), why)
          // The version that has taken over does it. And where the database had no time for it, it was
          // not tried.
          Outdated | Again(_) => break
          Broken(_) => {
            if !self.came_back(it.id) {
              return self.told_again(it.id)
            }
            guard counts is Some(counts) &&
              counts.failed(it.id, (self.clock)(), self.patience()) else {
              return Waiting
            }
            let heard = self.end(it, GaveUp, for_review)
            counts.over(it.id)
            return heard
          }
        }
    }
    if outcome.nowhere {
      match self.within(tx => self.ending(tx, it.id)) {
        // The one before it was seen to in the meantime, and it comes after something else now.
        Some(None) => {
          // Nothing was seen to, and it would stand before all the others for ever.
          if against == looked {
            return self.end(it, Refused(earlier_not_done), for_review)
          }
          looked = against
          continue
        }
        // It has ended with that.
        Some(Some("done")) => ()
        // It takes nothing back, and is something else than what was said before.
        _ => return self.told_again(it.id)
      }
    }
    if counts is Some(counts) {
      counts.over(it.id)
    }
    if against is Some(_) || (answers(it) is Some(_) && self.kept_back(it)) {
      // Nobody else does it once this one has ended.
      self.within(unsure=Anew, tx => self.let_go(tx, it))
    }
    return Done(outcome)
  }
  let _ = self.came_back(it.id)
  Waiting
}

///|
/// It ends without having been done; or it has ended another way meanwhile, and that counts.
async fn Desk::end(
  self : Desk,
  it : @land.Received,
  conclusion : @land.Conclusion,
  why : @plan.RefusalPlan,
) -> Heard raise @run.Stop {
  if self.conclude(it, conclusion) {
    Refused(why)
  } else {
    self.told_again(it.id)
  }
}

///|
/// It has ended before: with the answer of that time.
async fn Desk::told_again(self : Desk, id : String) -> Heard raise @run.Stop {
  let ending = self.within(async fn(tx) {
    let rows = tx.query(
      "SELECT \"conclusion\", \"reason\", \"status\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.parameter(1, Text(0, 0))}",
      [Text(id)],
    )
    guard rows is [row] else { return ("", "", 0) }
    let word = (v : @driver.SqlValue?) => {
      if v is Some(Text(s)) {
        s
      } else {
        ""
      }
    }
    let status = if row.get_at(2) is Some(Int(n)) { n.to_int() } else { 0 }
    (word(row.get_at(0)), word(row.get_at(1)), status)
  })
  match ending {
    ("done", _, _) => {
      let it = self.look(id)
      if it.cause is Asked(_) {
        // The key of the report is that of its event: this only reads the first answer.
        let outcome = (self.dispatch)(self.cause_of(it, None)) catch {
          _ if @async.is_being_cancelled() => raise Broken("stopped")
          err =>
            match self.stop(err) {
              Refused(why, ..) => return Refused(why)
              Outdated | Again(_) => return Waiting
              stop => raise stop
            }
        }
        return Done(outcome)
      }
      Done({ ..nothing_done, replayed: true, })
    }
    ("refused", "earlier_not_done", _) => Refused(for_review)
    ("refused", code, status) => Refused({ code, status, })
    ("closed", _, _) => Refused(already_closed)
    ("gave_up" | "differs", _, _) => Refused(for_review)
    _ => Waiting
  }
}

///|
/// What to dispatch for it. Who has told it is put together again from what was kept: another
/// system and a task of the application have a name, and nothing else is asked of them.
fn Desk::cause_of(
  self : Desk,
  it : @land.Received,
  against : String?,
) -> @run.Cause raise @run.Stop {
  match (it.cause, it.host) {
    (Asked(interaction), _) => {
      guard self.program.ask(interaction) is Some(ask) && it.by is [by] else {
        raise Broken("nothing is received as \{interaction}")
      }
      Reported(
        received=it.id,
        interaction~,
        by={
          kind: ask.who.kind,
          name: by.kind,
          id: by.id,
          claims: [],
          layers: [],
          until: None,
        },
        cells=it.cells,
      )
    }
    (Completed(process), Some(host)) =>
      Answered(
        received=Some(it.id),
        process~,
        host~,
        against~,
        Completed(it.cells),
      )
    (Failed(process), Some(host)) => {
      let word = (name : String) => {
        if it.cells.get(name) is Some(Text(s)) {
          s
        } else {
          ""
        }
      }
      Answered(
        received=Some(it.id),
        process~,
        host~,
        against~,
        Failed(code=word("code"), message=word("message")),
      )
    }
    _ => raise Broken("nothing is received that way")
  }
}

///|
/// By which a report is known: the columns `reported` names. Their digest, as they may be personal
/// data; it is worked out with a key of the application then, or whoever has the table could try all
/// numbers of a telephone.
fn Desk::report_key(
  self : Desk,
  interaction : String,
  cells : @plan.Cells,
) -> String raise @run.Stop {
  guard self.program.ask(interaction)
    is Some({ once: Some(Reported(columns, ..)), items, .. }) else {
    raise Broken("\{interaction} is not declared as something reported")
  }
  let all = []
  for column in columns {
    all.push(spelled(cells.get(column).unwrap_or(Null)))
  }
  let text = all.join("")
  if items.iter().any(i => columns.contains(i.name) && i.ty.hides()) {
    guard self.program.digest_keys is [name, ..] else {
      raise Broken(
        "\{interaction} is known by something personal, and there is no digest key",
      )
    }
    (self.digest)(name, text)
  } else {
    @digest.sha256_hex(text)
  }
}

///|
/// No two rows of values are spelled alike.
fn spelled(value : @plan.Value) -> String raise @run.Stop {
  match value {
    Null => "n;"
    Text(s) => "t\{s.length()}:\{s}"
    Int(n) => "i\{n};"
    Bool(b) => "b\{b};"
    _ => raise Broken("a report cannot be known by such a column")
  }
}

///|
/// The row a key is of. None where nothing was ever to be sent under it.
async fn Desk::host_of(
  self : Desk,
  process : String,
  key : String,
) -> @plan.RowKey? raise @run.Stop {
  guard self.program.process(process) is Some(p) &&
    key.strip_prefix(request_key(process, { entity: p.entity, id: "", }))
    is Some(id) else {
    return None
  }
  let host : @plan.RowKey = { entity: p.entity, id: id.to_owned(), }
  let rows = self.driver.query(
    "SELECT 1 FROM \{@names.kernel_table(Request)} WHERE \"process\" = \{self.parameter(1, Text(0, 0))} AND \"host_entity\" = \{self.parameter(2, Text(0, 0))} AND \"host_id\" = \{self.parameter(3, Text(0, 0))}",
    [Text(process), Text(host.entity), Text(host.id)],
  ) catch {
    err => raise self.stop(err)
  }
  if rows.is_empty() {
    None
  } else {
    Some(host)
  }
}

///|
/// The process, the row and whether it is done; None for a report.
fn answers(it : @land.Received) -> (String, @plan.RowKey, Bool)? {
  match (it.cause, it.host) {
    (Completed(p), Some(host)) => Some((p, host, true))
    (Failed(p), Some(host)) => Some((p, host, false))
    _ => None
  }
}
