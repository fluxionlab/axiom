///|
/// How a wait has ended.
#derive(Eq, Debug)
pub(all) enum Waited {
  Ready(Seen)
  /// The time is up; the row as it was last seen.
  NotYet(Seen)
  /// There is no such row, or he does not see it.
  NotThere
}

///|
/// How long it is until the next look by itself: at first, and at most, in milliseconds.
const FIRST_PAUSE : Int64 = 100L

///|
const LONGEST_PAUSE : Int64 = 2000L

///|
/// Waits until the row of the query has come to `until`, for so many milliseconds at most.
///
/// It is not told what has changed: it looks at the database, waits for a ring or a while, and looks
/// again. Each look is a query like any other, so somebody who is suspended meanwhile, or whose
/// credentials run out, is refused. Between two looks it has neither a transaction nor a connection.
pub async fn wait(
  env : @run.Env,
  tables : @land.Tables,
  bells : Bells,
  by : @plan.ByPlan,
  wait : @plan.WaitPlan,
  args : @plan.Cells,
  within~ : Int64,
) -> Waited raise @run.Stop {
  ignore(tables)
  Site::of(env).wait(bells, by, wait, args, within~)
}

///|
async fn Site::wait(
  self : Site,
  bells : Bells,
  by : @plan.ByPlan,
  wait : @plan.WaitPlan,
  args : @plan.Cells,
  within~ : Int64,
) -> Waited raise @run.Stop {
  let query = wait.query
  may_wait(wait)
  let until = through_shows(wait.until, query)
  let end = self.clock.now() + within
  let (first, entities) = self.prepared(by, query, args, until=Some(until))
  let bell = bells.hang(entities)
  defer bells.take_down(bell)
  let mut pause = FIRST_PAUSE
  let mut statement = first
  for ;; {
    // From here on: what is committed after this look rings, and what was before is seen by it.
    bell.quiet()
    guard self.run(statement, by, query).rows is [(row, ready), ..] else {
      return NotThere
    }
    if ready {
      return Ready(row)
    }
    let left = end - self.clock.now()
    if left <= 0L {
      return NotYet(row)
    }
    let rung = bell.heard(
      self.clock,
      within=if left < pause { left } else { pause },
    ) catch {
      e => raise Broken("the clock of the application has failed: \{e}")
    }
    if !rung {
      pause = if pause * 2L < LONGEST_PAUSE {
        pause * 2L
      } else {
        LONGEST_PAUSE
      }
    }
    statement = self.prepared(by, query, args, until=Some(until)).0
  }
}

///|
/// A wait asks the same again and again, so it takes a query of one row that puts no look on record
/// and hands over no secret. It is checked when the application is opened; here it is made sure of.
fn may_wait(wait : @plan.WaitPlan) -> Unit raise @run.Stop {
  let query = wait.query
  if query.at_most != 1 {
    raise Broken("\{wait.name}: only a query of one row can be waited for")
  }
  let kept = query.shows
    .iter()
    .any(s => {
      s.what is Column(path, ..) && (path.ty.on_record() || path.ty.secret())
    })
  if query.on_record || kept {
    raise Broken(
      "\{wait.name}: what is secret or put on record is not waited for",
    )
  }
}

///|
/// The condition about what the query hands over, said of the row itself.
fn through_shows(
  x : @plan.Ast,
  query : @plan.QueryPlan,
) -> @plan.Ast raise @run.Stop {
  match x {
    Cell(Line, { hops: [], column, .. }) =>
      match
        query.shows.iter().find_first(s => s.name == column).map(s => s.what) {
        Some(Id) => IdOf(Line)
        Some(Column(path, if_visible=false)) => Cell(Line, path)
        Some(Told(y, _)) => y
        Some(Column(_, if_visible=true)) | None =>
          raise Broken(
            "a wait asks \{column}, which \{query.name} does not show",
          )
      }
    Lit(_) | Now => x
    Apply(op, parts) => {
      let out = []
      for p in parts {
        out.push(through_shows(p, query))
      }
      Apply(op, out)
    }
    _ => raise Broken("a wait asks only what \{query.name} shows")
  }
}
