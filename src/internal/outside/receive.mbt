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
let not_found : @plan.RefusalPlan = { code: "not_found", status: 404, }

///|
async fn Desk::receive(self : Desk, told : Told) -> Heard raise @run.Stop {
  let (cause, host, their_key, by, cells) = match told {
    Reported(interaction~, by~, cells~) =>
      (
        @plan.RootKey::Asked(interaction),
        None,
        self.report_key(interaction, cells),
        by,
        cells,
      )
    Answered(process~, by~, key~, reply) => {
      guard self.host_of(process, key) is Some(host) else {
        return Refused(not_found)
      }
      match reply {
        Completed(cells) =>
          (@plan.RootKey::Completed(process), Some(host), key, by, cells)
        Failed(code~, message~) => {
          let cells : @plan.Cells = {
            "code": Text(code),
            "message": Text(message),
          }
          (Failed(process), Some(host), key, by, cells)
        }
        Accepted => {
          guard self.program.process(process) is Some(p) else {
            return Refused(not_found)
          }
          self.accepted(p, host)
          return Done(nothing_done)
        }
      }
    }
  }
  let (id, kept) = self.keep(cause, host, their_key, by, cells)
  let id = match kept {
    New => id
    Same(id, None) => id
    Same(id, Some(Done)) => {
      let it = self.look(id)
      // Nobody can tell whether it is an old letter once more or the other side has changed its mind
      // again.
      if self.turned_since(it) && answers(it) is Some((process, host, _)) {
        self.within(tx => {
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
  self.in_turn(id, None)
}

///|
/// Does what was received before it, then it.
async fn Desk::in_turn(
  self : Desk,
  id : String,
  counts : Counts?,
) -> Heard raise @run.Stop {
  let it = self.look(id)
  if self.done_before(it, counts) {
    self.attempt(it, counts)
  } else {
    Waiting
  }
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
  /// One that was done and says the opposite.
  Against(String)
  /// One that says the same in other words, or one that was done after this was received.
  Alike
  /// One that has not been done, and somebody has to see to it first.
  Unheard
  /// One that is still to be done.
  Coming
}

///|
async fn Desk::before(
  self : Desk,
  it : @land.Received,
) -> Before raise @run.Stop {
  guard answers(it) is Some((process, host, completed)) else { return Nothing }
  self.within(async fn(tx) {
    match @land.standing(tx, self.tables, process~, host~, before=it.id) {
      None => Nothing
      Some({ conclusion: Some(Done), completed: said, received, }) =>
        if said == completed {
          Alike
        } else {
          Against(received)
        }
      Some({ conclusion: None, .. }) => Coming
      Some(_) => Unheard
    }
  })
}

///|
/// Does one thing that was received, and sees to it that it ends. It is `Waiting` exactly when it
/// has not.
async fn Desk::attempt(
  self : Desk,
  it : @land.Received,
  counts : Counts?,
) -> Heard raise @run.Stop {
  match self.begin(it.id) {
    Go => ()
    TooOften => return self.end(it, GaveUp, for_review)
    Ended => return self.told_again(it.id)
  }
  for _ in 0..<Attempts {
    let against = match self.before(it) {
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
          // The version that has taken over does it.
          Outdated => break
          Again(_) | Broken(_) => {
            if !self.came_back(it.id) {
              return self.told_again(it.id)
            }
            return if counts is Some(counts) &&
              counts.failed(it.id, (self.clock)(), self.patience()) {
              self.end(it, GaveUp, for_review)
            } else {
              Waiting
            }
          }
        }
    }
    // The one before it has been seen to in the meantime: it comes after something else now.
    if outcome.nowhere && against is Some(_) && self.is_open(it.id) {
      continue
    }
    if counts is Some(counts) {
      counts.of.remove(it.id)
    }
    if against is Some(_) || (answers(it) is Some(_) && self.kept_back(it)) {
      self.within(tx => self.let_go(tx, it))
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
async fn Desk::is_open(self : Desk, id : String) -> Bool raise @run.Stop {
  self.within(tx => self.ending(tx, id)) is Some(None)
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
              Outdated => return Waiting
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
/// data and stay when those are erased.
fn Desk::report_key(
  self : Desk,
  interaction : String,
  cells : @plan.Cells,
) -> String raise @run.Stop {
  guard self.program.ask(interaction)
    is Some({ once: Some(Reported(columns, ..)), .. }) else {
    raise Broken("\{interaction} is not declared as something reported")
  }
  let all = []
  for column in columns {
    all.push(spelled(cells.get(column).unwrap_or(Null)))
  }
  @digest.sha256_hex(all.join(""))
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
