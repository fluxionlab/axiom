///|
/// What has not ended for so long is told, though it is still tried: it keeps every timer waiting.
const TooLong : Int64 = 3_600_000

///|
async fn Desk::minds(self : Desk, by : @plan.ByPlan) -> Unit raise @run.Stop {
  let refused = @run.Refused(
    { code: "not_allowed", status: 403, },
    at="unfinished",
    about=None,
  )
  guard self.program.unfinished is Some({ who: Some(who), .. }) else {
    raise refused
  }
  (self.admit)(who, by) catch {
    err => raise self.stop(err)
  }
}

///|
async fn Desk::leftovers(
  self : Desk,
  by : @plan.ByPlan,
) -> Array[Leftover] raise @run.Stop {
  self.minds(by)
  self.within(async fn(tx) {
    let some = (which : String) => {
      "SELECT \"id\", \"name\", \"host_entity\", \"host_id\", \"at\", \"conclusion\", \"reason\", \"cause\", \"shape\" FROM \{@names.kernel_table(Received)} WHERE \{which}"
    }
    // Apart, as each has an index of its own: with an OR between them SQLite reads the whole table.
    let given_up = some("\"conclusion\" IN ('refused', 'gave_up', 'differs')")
    let still_tried = some(
      "\"conclusion\" IS NULL AND \"at\" <= \{self.parameter(1, Int)}",
    )
    let rows = tx.query(
      "\{given_up} UNION ALL \{still_tried} ORDER BY \"at\", \"id\"",
      [Int((self.clock)() - TooLong)],
    )
    let of_nobody = @land.of_nobody_yet(tx, self.tables)
    let out = []
    for row in rows {
      guard row.get_at(0) is Some(Text(id)) &&
        row.get_at(1) is Some(Text(at)) &&
        row.get_at(4) is Some(Int(since)) else {
        raise @run.Broken("something received that is not whole")
      }
      let host = match (row.get_at(2), row.get_at(3)) {
        (Some(Text(entity)), Some(Text(id))) =>
          Some(@plan.RowKey::{ entity, id, })
        _ => None
      }
      let why = match (row.get_at(5), row.get_at(6)) {
        (Some(Text("refused")), Some(Text(code))) if code == told_otherwise.code => {
          guard row.get_at(7) is Some(Text(cause)) &&
            row.get_at(8) is Some(Text(shape)) else {
            raise @run.Broken("something received that is not whole")
          }
          let items = self.tables.received_otherwise(cause, at, shape)
          "\{code}: \{items.join(", ")}"
        }
        (Some(Text("refused")), Some(Text(code))) => code
        (Some(Text(word)), _) => word
        _ => "still_tried"
      }
      out.push(Leftover::{
        id,
        at,
        row: host,
        since,
        why,
        of_nobody: of_nobody.get(id).unwrap_or([]),
      })
    }
    let otherwise = self.requests_otherwise(tx)
    // One that says the opposite and could not be done is among those above already.
    for one in self.troubles(tx) {
      let (trouble, since) = one
      if trouble.kind != "turned_undone" {
        let id = trouble_id(trouble)
        let items = otherwise.get(id).unwrap_or([])
        out.push(Leftover::{
          id,
          at: trouble.at,
          row: trouble.row,
          since,
          why: if items.is_empty() {
            trouble.kind
          } else {
            "\{trouble.kind}: \{items.join(", ")}"
          },
          of_nobody: [],
        })
      }
    }
    for one in self.unsent(tx) {
      out.push(one)
    }
    for due in self.overdue(tx) {
      out.push(Leftover::{
        id: trouble_id(due.trouble(NotFired)),
        at: due.timer,
        row: Some(due.host),
        since: due.at,
        why: NotFired,
        of_nobody: [],
      })
    }
    out.sort_by((a, b) => (a.since, a.id).compare((b.since, b.id)))
    out
  })
}

///|
/// Which items of each request that was not sent for that were declared otherwise when it was put down, by
/// the id of the trouble with it.
async fn Desk::requests_otherwise(
  self : Desk,
  tx : &@driver.TransactionConn,
) -> Map[String, Array[String]] {
  let kind = "content_otherwise"
  let rows = tx.query(
    "SELECT r.\"process\", r.\"host_entity\", r.\"host_id\", r.\"shape\" FROM \{@names.kernel_table(Trouble)} t JOIN \{@names.kernel_table(Request)} r ON r.\"process\" = t.\"at\" AND r.\"host_entity\" = t.\"row_entity\" AND r.\"host_id\" = t.\"row_id\" WHERE t.\"kind\" = '\{kind}' AND t.\"closed_at\" IS NULL",
    [],
  )
  let out : Map[String, Array[String]] = Map([])
  for row in rows {
    guard row.values is [Text(process), Text(entity), Text(id), Text(shape)] else {
      raise @run.Broken("a request that is not whole")
    }
    let trouble : @land.Trouble = {
      kind,
      at: process,
      row: Some({ entity, id, }),
      due: None,
    }
    out[trouble_id(trouble)] = self.tables.request_otherwise(process, shape)
  }
  out
}

///|
/// It is sent after all, if it can be by now. Only what was left because it could not be told.
async fn Desk::send_again(
  self : Desk,
  trouble : @land.Trouble,
) -> Heard raise @run.Stop {
  guard trouble
    is {
      kind: "content_otherwise"
      | "content_missing",
      at: process,
      row: Some(host),
      ..
    } else {
    return Refused(already_done)
  }
  self.within(unsure=LookFirst, async fn(tx) {
    let at = (self.clock)()
    let again = tx.execute(
      "UPDATE \{@names.kernel_table(Request)} SET \"step\" = CASE WHEN \"tries\" = 0 THEN 'to_send' ELSE 'asked' END, \"next_at\" = \{self.parameter(1, Int)} WHERE \{self.request_of(2)} AND \"step\" = 'left'",
      [Int(at), Text(process), Text(host.entity), Text(host.id)],
    )
    @land.settle(tx, self.tables, trouble, why=Some("once more"), at~)
    if again.rows_affected == 0L {
      Refused(already_done)
    } else {
      Waiting
    }
  })
}

///|
const NotFired = "not_fired"

///|
/// Nobody sends, or not fast enough. The first attempt is due when it is asked for.
async fn Desk::unsent(
  self : Desk,
  tx : &@driver.TransactionConn,
) -> Array[Leftover] {
  let rows = tx.query(
    "SELECT \"process\", \"host_entity\", \"host_id\", \"next_at\" FROM \{@names.kernel_table(Request)} WHERE \{@land.under_way} AND \"next_at\" <= \{self.parameter(1, Int)}",
    [Int((self.clock)() - TooLong)],
  )
  let out = []
  for row in rows {
    guard row.get_at(0) is Some(Text(at)) &&
      row.get_at(1) is Some(Text(entity)) &&
      row.get_at(2) is Some(Text(id)) &&
      row.get_at(3) is Some(Int(since)) else {
      raise @run.Broken("a request that is not whole")
    }
    let host : @plan.RowKey = { entity, id, }
    out.push(Leftover::{
      id: request_key(at, host),
      at,
      row: Some(host),
      since,
      why: "not_sent",
      of_nobody: [],
    })
  }
  out
}

///|
/// What somebody has to look at that is not something received, and since when; or what he has seen
/// to.
async fn Desk::troubles(
  self : Desk,
  tx : &@driver.TransactionConn,
  closed~ : Bool = false,
) -> Array[(@land.Trouble, Int64)] {
  ignore(self)
  let rows = tx.query(
    "SELECT \"kind\", \"at\", \"row_entity\", \"row_id\", \"due\", \"since\" FROM \{@names.kernel_table(Trouble)} WHERE \"closed_at\" IS \{if closed { "NOT NULL" } else { "NULL" }}",
    [],
  )
  let out = []
  for row in rows {
    guard (0).until(5).map(i => row.get_at(i)).collect()
      is [
        Some(Text(kind)),
        Some(Text(at)),
        Some(Text(entity)),
        Some(Text(id)),
        Some(Text(due)),
      ] &&
      row.get_at(5) is Some(Int(since)) else {
      raise @run.Broken("a trouble that is not whole")
    }
    let trouble : @land.Trouble = {
      kind,
      at,
      row: if entity == "" {
        None
      } else {
        Some({ entity, id, })
      },
      due: if due == "" {
        None
      } else {
        Some(@string.parse_int64(due))
      },
    }
    out.push((trouble, since))
  }
  out
}

///|
fn trouble_id(trouble : @land.Trouble) -> String {
  let row = match trouble.row {
    Some(row) => "\{row.entity.length()}.\{row.entity}.\{row.id}"
    None => ""
  }
  let due = trouble.due.map(t => t.to_string()).unwrap_or("")
  "\{trouble.kind}.\{trouble.at.length()}.\{trouble.at}.\{due}.\{row}"
}

///|
/// Once more, by somebody's wish. Of several tellings under one key only one can be done.
async fn Desk::try_again(
  self : Desk,
  by : @plan.ByPlan,
  id : String,
) -> Heard raise @run.Stop {
  self.minds(by)
  let what = self.within(unsure=Anew, async fn(tx) {
    match self.choose(tx, id) {
      Some({ code: "not_found", .. }) => self.other(tx, id)
      Some(why) => No(why)
      None => Received
    }
  })
  match what {
    No(why) => Refused(why)
    Received => self.in_turn(id, None)
    Told({ due: None, .. } as trouble) => self.send_again(trouble)
    Told(trouble) => self.fire_again(trouble)
    // Nobody has given it up.
    Overdue(_) => Refused(kept_waiting)
  }
}

///|
/// What somebody can have in mind by an id.
priv enum Meant {
  Received
  Told(@land.Trouble)
  Overdue(Due)
  No(@plan.RefusalPlan)
}

///|
/// What it is where it is nothing received.
async fn Desk::other(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> Meant {
  let is_it = (one : (@land.Trouble, Int64)) => trouble_id(one.0) == id
  if self.troubles(tx).iter().find_first(is_it) is Some((trouble, _)) {
    return Told(trouble)
  }
  if self
    .overdue(tx)
    .iter()
    .find_first(d => trouble_id(d.trouble(NotFired)) == id)
    is Some(due) {
    return Overdue(due)
  }
  if self.unsent(tx).iter().any(one => one.id == id) {
    return No(kept_waiting)
  }
  if self.troubles(tx, closed=true).iter().any(is_it) {
    return No(already_closed)
  }
  No(not_found)
}

///|
async fn Desk::close(
  self : Desk,
  by : @plan.ByPlan,
  id : String,
  why : String,
) -> Unit raise @run.Stop {
  self.minds(by)
  if @text.is_blank(why) {
    raise Broken("closing what is left over takes a reason")
  }
  let reason = "\{by.name} \{by.id}: \{why}"
  let answer = self.within(unsure=LookFirst, async fn(tx) {
    let at = (self.clock)()
    match self.ending(tx, id) {
      None => {
        // A timer does not go off for this moment then, but it does for another.
        let trouble = match self.other(tx, id) {
          Told(trouble) => trouble
          Overdue(due) => {
            let trouble = due.trouble(NotFired)
            @land.note(tx, self.tables, trouble, at~)
            trouble
          }
          No(why) => return Some(why)
          Received => return Some(not_found)
        }
        @land.settle(tx, self.tables, trouble, why=Some(reason), at~)
        return None
      }
      Some(Some("closed")) => return Some(already_closed)
      Some(Some("done")) => return Some(already_done)
      _ => ()
    }
    @land.conclude(tx, self.tables, id, Closed(reason), at~)
    // It will not be done: what is anybody's in it is not kept for that.
    let _ = tx.execute(
      "DELETE FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.parameter(1, Text(0, 0))}",
      [Text(id)],
    )
    if @land.received(tx, self.tables, id) is Some(it) {
      self.let_go(tx, it)
    }
    None
  })
  if answer is Some(why) {
    raise Refused(why, at="unfinished", about=None)
  }
}
