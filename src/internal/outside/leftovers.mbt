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
    let rows = tx.query(
      "SELECT \"id\", \"name\", \"host_entity\", \"host_id\", \"at\", \"conclusion\", \"reason\" FROM \{@names.kernel_table(Received)} WHERE \"conclusion\" IN ('refused', 'gave_up', 'differs') OR (\"conclusion\" IS NULL AND \"at\" <= \{self.parameter(1, Int)}) ORDER BY \"at\", \"id\"",
      [Int((self.clock)() - TooLong)],
    )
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
        (Some(Text("refused")), Some(Text(code))) => code
        (Some(Text(word)), _) => word
        _ => "still_tried"
      }
      out.push(Leftover::{ id, at, row: host, since, why, })
    }
    // One that says the opposite and could not be done is among those above already.
    for one in self.troubles(tx) {
      let (trouble, since) = one
      if trouble.kind != "turned_undone" {
        out.push(Leftover::{
          id: trouble_id(trouble),
          at: trouble.at,
          row: trouble.row,
          since,
          why: trouble.kind,
        })
      }
    }
    // Nobody sends, or not fast enough. The first attempt is due when it is asked for.
    let waiting = tx.query(
      "SELECT \"process\", \"host_entity\", \"host_id\", \"next_at\" FROM \{@names.kernel_table(Request)} WHERE \{@land.under_way} AND \"next_at\" <= \{self.parameter(1, Int)}",
      [Int((self.clock)() - TooLong)],
    )
    for row in waiting {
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
      })
    }
    out.sort_by((a, b) => (a.since, a.id).compare((b.since, b.id)))
    out
  })
}

///|
/// What somebody has to look at though nothing is left to be done, and since when.
async fn Desk::troubles(
  self : Desk,
  tx : &@driver.TransactionConn,
) -> Array[(@land.Trouble, Int64)] {
  let rows = tx.query(
    "SELECT \"kind\", \"at\", \"row_entity\", \"row_id\", \"due\", \"since\" FROM \{@names.kernel_table(Trouble)} WHERE \"closed_at\" IS NULL",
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
  let answer = self.within(async fn(tx) {
    match self.choose(tx, id) {
      Some({ code: "not_found", .. }) if self.trouble(tx, id) is Some(_) =>
        // Nothing of it is left to be done.
        Some(already_done)
      answer => answer
    }
  })
  match answer {
    Some(why) => Refused(why)
    None => self.in_turn(id, None)
  }
}

///|
async fn Desk::trouble(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> @land.Trouble? {
  self.troubles(tx).map(t => t.0).iter().find_first(t => trouble_id(t) == id)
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
  let answer = self.within(async fn(tx) {
    match self.ending(tx, id) {
      None => {
        guard self.trouble(tx, id) is Some(trouble) else {
          return Some(not_found)
        }
        @land.settle(
          tx,
          self.tables,
          trouble,
          why=Some(reason),
          at=(self.clock)(),
        )
        return None
      }
      Some(Some("closed")) => return Some(already_closed)
      Some(Some("done")) => return Some(already_done)
      _ => ()
    }
    @land.conclude(tx, self.tables, id, Closed(reason), at=(self.clock)())
    if @land.received(tx, self.tables, id) is Some(it) {
      self.let_go(tx, it)
    }
    None
  })
  if answer is Some(why) {
    raise Refused(why, at="unfinished", about=None)
  }
}
