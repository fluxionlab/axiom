///|
#derive(Eq, Debug)
pub(all) enum Waited {
  Ready(Seen)
  /// It has not come to anything yet, which says nothing of whether it will.
  NotYet(Seen)
  /// He sees no such row.
  NotThere
}

///|
/// How long it is until the next look by itself: at first, and at most, in milliseconds.
const FIRST_PAUSE : Int64 = 100L

///|
const LONGEST_PAUSE : Int64 = 2000L

///|
/// Waits until the row of the query has come to what is waited for, for so many milliseconds at
/// most.
///
/// It is not told what has changed: it looks at the database, waits for a ring or a while, and looks
/// again. Each look is a query like any other, with everything made sure of anew, so somebody who is
/// suspended meanwhile, or whose credentials run out, is refused. Between two looks it has neither a
/// transaction nor a connection.
pub async fn wait(
  env : @run.Env,
  tables : @land.Tables,
  bells : Bells,
  by : @plan.ByPlan,
  wait : @plan.WaitPlan,
  args : @plan.Cells,
  within~ : Int64,
) -> Waited raise @run.Stop {
  wait_with(Pause::real(), env, tables, bells, by, wait, args, within~)
}

///|
async fn wait_with(
  pause : Pause,
  env : @run.Env,
  tables : @land.Tables,
  bells : Bells,
  by : @plan.ByPlan,
  wait : @plan.WaitPlan,
  args : @plan.Cells,
  within~ : Int64,
) -> Waited raise @run.Stop {
  guard env.program.waits.iter().find_first(w => w.name == wait.name)
    is Some(declared) &&
    (physical_equal(declared, wait) || declared == wait) else {
    raise Broken("\{wait.name}: not a wait this application was opened with")
  }
  let question = Question::new(env, tables, by, wait.query, args)
  let query = wait.query
  may_wait(env.program, wait)
  let until = Some(through_shows(wait.until, query))
  let end = (pause.now)() + within
  let mut now = (env.clock)()
  let mut statement = question.prepared(now, after=None, until~)
  let bell = bells.hang(statement.entities)
  defer bells.take_down(bell)
  let mut long = FIRST_PAUSE
  for ;; {
    // What was committed before this look is seen by it, and what is committed after it rings.
    let looked = question.run(
      statement,
      Asker::alone(env.driver),
      now,
      after=None,
    )
    guard looked.rows is [row, ..] else { return NotThere }
    if row.ready {
      return Ready(row.seen)
    }
    let left = end - (pause.now)()
    if left <= 0L {
      return NotYet(row.seen)
    }
    let rung = bell.heard(pause, within=@cmp.minimum(left, long)) catch {
      e => raise Broken("\{wait.name}: \{e}")
    }
    if !rung {
      long = @cmp.minimum(long * 2L, LONGEST_PAUSE)
    }
    now = (env.clock)()
    statement = question.prepared(now, after=None, until~)
  }
}

///|
/// A wait asks the same again and again, so it takes a query of one row that puts no look on record
/// and hands over no secret. It is checked when the application is opened; here it is made sure of.
fn may_wait(
  program : @plan.Program,
  wait : @plan.WaitPlan,
) -> Unit raise @run.Stop {
  let query = wait.query
  if query.at_most != 1 {
    raise Broken("\{wait.name}: only a query of one row can be waited for")
  }
  let kept = query.shows
    .iter()
    .any(s => {
      s.what is Column(path, ..) &&
      (goes_on_record(program, path) || path.ty.secret())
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
        // Of a version it can only be asked whether there is a row.
        Some(Id | Version(None)) => IdOf(Line)
        Some(Version(Some(path))) => Cell(Line, path)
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
