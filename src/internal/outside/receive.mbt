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
let still_tried : @plan.RefusalPlan = { code: "still_tried", status: 409, }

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
        Accepted => raise Broken("not written yet")
      }
    }
  }
  let (id, kept) = self.keep(cause, host, their_key, by, cells)
  let id = match kept {
    New => id
    Same(id, None) => id
    Same(id, Some(Done)) => return self.told_again(id)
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
/// Does one thing that was received, and sees to it that it ends. It is `Waiting` exactly when it
/// has not.
async fn Desk::attempt(
  self : Desk,
  it : @land.Received,
  counts : Counts?,
) -> Heard raise @run.Stop {
  match self.begin(it.id) {
    Go => ()
    TooOften => return self.give_up(it.id)
    Ended => return self.told_again(it.id)
  }
  let outcome = (self.dispatch)(self.cause_of(it)) catch {
    _ if @async.is_being_cancelled() => raise Broken("stopped")
    err =>
      match self.stop(err) {
        Refused(why, ..) =>
          return if self.conclude(it.id, Refused(why)) {
            Refused(why)
          } else {
            self.told_again(it.id)
          }
        // The version that has taken over does it.
        Outdated => {
          let _ = self.came_back(it.id)
          return Waiting
        }
        Again(_) | Broken(_) => {
          if !self.came_back(it.id) {
            return self.told_again(it.id)
          }
          return if counts is Some(counts) &&
            counts.failed(it.id, (self.clock)(), self.patience()) {
            self.give_up(it.id)
          } else {
            Waiting
          }
        }
      }
  }
  if counts is Some(counts) {
    counts.of.remove(it.id)
  }
  Done(outcome)
}

///|
async fn Desk::give_up(self : Desk, id : String) -> Heard raise @run.Stop {
  if self.conclude(id, GaveUp) {
    Refused(for_review)
  } else {
    self.told_again(id)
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
        let outcome = (self.dispatch)(self.cause_of(it)) catch {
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
      Done({
        event: None,
        result: None,
        given: Map([]),
        born: [],
        replayed: true,
        nowhere: false,
      })
    }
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
      Answered(received=Some(it.id), process~, host~, Completed(it.cells))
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
/// The row a key is of. None where it is no key of this process.
fn Desk::host_of(self : Desk, process : String, key : String) -> @plan.RowKey? {
  guard self.program.process(process) is Some(p) else { return None }
  let before = request_key(process, { entity: p.entity, id: "", })
  match key.strip_prefix(before) {
    Some(id) if id.length() > 0 =>
      Some({ entity: p.entity, id: id.to_owned(), })
    _ => None
  }
}
