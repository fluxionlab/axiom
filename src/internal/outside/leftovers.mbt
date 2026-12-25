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
        (Some(Text(entity)), Some(Text(id))) => Some(@plan.RowKey::{ entity, id, })
        _ => None
      }
      let why = match (row.get_at(5), row.get_at(6)) {
        (Some(Text("refused")), Some(Text(code))) => code
        (Some(Text(word)), _) => word
        _ => "still_tried"
      }
      out.push(Leftover::{ id, at, row: host, since, why, })
    }
    out
  })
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
    match self.ending(tx, id) {
      None => return Some(not_found)
      Some(Some("closed")) => return Some(already_closed)
      Some(Some("done")) => return Some(already_done)
      _ => ()
    }
    if self.other_is_done(tx, id) {
      return Some(already_done)
    }
    self.reopen(tx, id)
    None
  })
  match answer {
    Some(why) => Refused(why)
    None => self.in_turn(id, None)
  }
}

///|
/// Whether another telling of the same thing has been done.
async fn Desk::other_is_done(
  self : Desk,
  tx : &@driver.TransactionConn,
  id : String,
) -> Bool raise @driver.DriverError {
  let received = @names.kernel_table(Received)
  !tx
  .query(
    "SELECT 1 FROM \{received} AS it JOIN \{received} AS other ON other.\"cause\" = it.\"cause\" AND other.\"name\" = it.\"name\" AND other.\"their_key\" = it.\"their_key\" WHERE it.\"id\" = \{self.parameter(1, Text(0, 0))} AND other.\"conclusion\" = 'done'",
    [Text(id)],
  )
  .is_empty()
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
  let answer = self.within(async fn(tx) {
    match self.ending(tx, id) {
      None => return Some(not_found)
      Some(Some("closed")) => return Some(already_closed)
      Some(Some("done")) => return Some(already_done)
      _ => ()
    }
    self.reopen(tx, id)
    @land.conclude(
      tx,
      self.tables,
      id,
      Closed("\{by.name} \{by.id}: \{why}"),
      at=(self.clock)(),
    )
    None
  })
  if answer is Some(why) {
    raise Refused(why, at="unfinished", about=None)
  }
}
