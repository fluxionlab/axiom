///|
/// The other side has answered a request of ours, or no attempt has told what became of it. Which
/// rules that has hangs on the state of the row, which is only looked at before it is held, and
/// asked again after.
async fn answered(
  run : Run,
  received : String?,
  process : String,
  host : @plan.RowKey,
  against : String?,
  answer : @run.Answer,
) -> @run.Outcome {
  let env = run.engine.env
  let tables = run.engine.tables
  let tx = run.held.tx()
  guard env.program.process(process) is Some(plan) else {
    raise @run.Stop::Broken("there is no process \{process}")
  }
  let at = match received {
    None => run.memory.since
    Some(id) => {
      guard @land.received(tx, tables, id) is Some(it) else {
        raise @run.Stop::Broken("there is nothing received under that id")
      }
      it.at
    }
  }
  let look = Store::new(tables, env.program)
  look.lacks.rows[host] = ()
  look.fetch(tx)
  let before = look.base.get(host).unwrap_or(None)
  let (root, steps) = answer_root(plan, before, against, answer)
  let cells = match answer {
    Completed(cells) => cells
    Failed(code~, message~) =>
      Map::from_array([("code", Text(code)), ("message", Text(message))])
    Unknown => Map([])
  }
  let work = Work::new(
    run,
    plan_of(run, root),
    None,
    _ => Caused(host, before.map(r => r.cells).unwrap_or(Map([]))),
    cells,
    at,
    None,
  )
  work.settle({ event: work.start, was: Some(work.start), })
  let row = work.ask(() => work.store.get(host))
  guard answer_root(plan, row, against, answer).0 == root else {
    raise @run.Stop::Again(
      "the state of the row has changed before it was held",
    )
  }
  let nowhere : @run.Outcome = {
    event: None,
    result: None,
    given: Map([]),
    versions: Map([]),
    born: [],
    replayed: false,
    nowhere: true,
  }
  // Whoever else had it has done it, or somebody has closed it.
  if received is Some(id) && has_ended(run, id) {
    return nowhere
  }
  guard row is Some(row) && !(root is Nowhere(_)) else {
    if received is Some(received) {
      work.came_too_late(received, plan, host, row is Some(_))
    }
    return nowhere
  }
  let turned = root is (TurnedCompleted(_) | TurnedFailed(_))
  if turned {
    guard received is Some(received) &&
      @land.standing(tx, tables, process~, host~, before=received)
      is Some(standing) &&
      Some(standing.received) == against else {
      return nowhere
    }
    // It says the same in other words. Unless somebody has moved the row to where the opposite would
    // have brought it, there is nothing to take back, and one of the two is wrong.
    if standing.completed == (answer is Completed(_)) &&
      !stands_against(plan, row, answer is Completed(_)) {
      work.take_now()
      let at = work.now.unwrap_or(work.received)
      @land.conclude(tx, tables, received, Differs, at~)
      return nowhere
    }
  }
  work.take_now()
  if answer is Completed(_) {
    work.payload_holds(process, plan.receipt, plan.checks, cells, kept=true)
    work.checks_hold(process, plan.receipt, plan.checks, cells)
    work.rows_told_of_are_there(process, plan.receipt, cells)
  }
  let work = { ..work, start: Caused(host, row.cells), }
  work.through(work => {
    work.starts(Some(host), row.cells)
    work.rules_from_start(steps)
  })
  work.finish({
    what: process,
    outcome: Done(ignoring=[]),
    payload: masked_answer(plan, answer, cells),
    personal: [],
    same: None,
    looked_at: Map([]),
    received,
    fired: [],
    troubles: if turned {
      [{ kind: "turned", at: process, row: Some(host), due: None, }]
    } else {
      []
    },
  })
}

///|
/// There is nothing to do for this answer, and that is its end: nobody waits for it, and what comes
/// after it is done. Somebody is told, unless the process says that to have it on record is enough.
async fn Work::came_too_late(
  self : Work,
  received : String,
  plan : @plan.ProcessPlan,
  host : @plan.RowKey,
  there : Bool,
) -> Unit {
  let (tx, tables) = (self.tx(), self.run.engine.tables)
  let open = tx.query(
    "SELECT \"id\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{tables.parameter(Text(0, 0), 1)} AND \"conclusion\" IS NULL",
    [Text(received)],
  ) catch {
    error => raise @run.stop_of(error)
  }
  guard open is [_, ..] else { return }
  self.take_now()
  let at = self.now.unwrap_or(self.received)
  @land.conclude(tx, tables, received, Done, at~)
  if !(there && plan.late is OnlyRecorded(_)) {
    @land.note(
      tx,
      tables,
      { kind: "nowhere", at: plan.name, row: Some(host), due: None, },
      at~,
    )
  }
}

///|
/// Whether what was received needs nobody any more. Two may be about to do the same: the one who
/// comes second is told so under the locks, or by the statement that concludes it, and then here.
async fn has_ended(run : Run, received : String) -> Bool {
  let found = run.held
    .tx()
    .query(
      "SELECT \"id\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{run.engine.tables.parameter(Text(0, 0), 1)} AND \"conclusion\" IN ('done', 'closed')",
      [Text(received)],
    ) catch {
      error => raise @run.stop_of(error)
    }
  !found.is_empty()
}

///|
/// Which plan an answer goes by, and its rules.
fn answer_root(
  plan : @plan.ProcessPlan,
  row : @plan.Stored?,
  against : String?,
  answer : @run.Answer,
) -> (@plan.RootKey, Array[@plan.StepPlan]) {
  let waits = row is Some(row) &&
    row.cells.get(plan.column) is Some(Text(state)) &&
    (
      plan.starts.contains(state) ||
      (state == plan.unknown && !(answer is Unknown))
    )
  let name = plan.name
  match (answer, waits) {
    (Unknown, true) => (Unknown(name), [plan.lost()])
    (Unknown, false) => (Nowhere(name), [])
    (Completed(_), true) => (Completed(name), plan.completed)
    (Failed(..), true) => (Failed(name), plan.failed)
    (Completed(_), false) if against is Some(_) && row is Some(_) =>
      (
        TurnedCompleted(name),
        if plan.turned is Rules(completed~, ..) {
          completed
        } else {
          []
        },
      )
    (Failed(..), false) if against is Some(_) && row is Some(_) =>
      (
        TurnedFailed(name),
        if plan.turned is Rules(failed~, ..) {
          failed
        } else {
          []
        },
      )
    (Completed(_), false) =>
      match plan.late {
        Rules(completed=[_, ..] as steps, failed=_) if row is Some(_) =>
          (LateCompleted(name), steps)
        _ => (Nowhere(name), [])
      }
    (Failed(..), false) =>
      match plan.late {
        Rules(completed=_, failed=[_, ..] as steps) if row is Some(_) =>
          (LateFailed(name), steps)
        _ => (Nowhere(name), [])
      }
  }
}

///|
fn masked_answer(
  plan : @plan.ProcessPlan,
  answer : @run.Answer,
  cells : @plan.Cells,
) -> @plan.Cells {
  guard answer is Completed(_) else {
    // What the other side says of a failure may name somebody: the code is enough here.
    let out : @plan.Cells = Map([])
    if cells.get("code") is Some(code) {
      out["code"] = code
    }
    return out
  }
  let out : @plan.Cells = Map([])
  for item in plan.receipt {
    if cells.get(item.name) is Some(value) {
      out[item.name] = masked(item.ty, value)
    }
  }
  out
}

///|
/// The moment in a column has come. Whether it still has, for this very moment and not yet done, is
/// asked again once the row is held.
async fn due(
  run : Run,
  name : String,
  host : @plan.RowKey,
  at : Int64,
) -> @run.Outcome {
  let env = run.engine.env
  let tables = run.engine.tables
  let tx = run.held.tx()
  guard env.program.timer(name) is Some(timer) else {
    raise @run.Stop::Broken("there is no timer \{name}")
  }
  let work = Work::new(
    run,
    plan_of(run, Due(name)),
    None,
    _ => Row(host),
    Map([]),
    run.memory.since,
    None,
  )
  work.settle({ event: work.start, was: Some(work.start), })
  work.take_now()
  let eyes = work.eyes(host=Row(host), event=Row(host))
  guard work.ask(() => work.store.get(host)) is Some(row) &&
    row.cells.get(timer.at) == Some(Int(at)) &&
    work.now is Some(now) &&
    at <= now &&
    @land.fired_at(tx, tables, timer=name, row=host) != Some(at) &&
    work.ask(() => @eval.holds(timer.while_, eyes)) else {
    return {
      event: None,
      result: None,
      given: Map([]),
      versions: Map([]),
      born: [],
      replayed: false,
      nowhere: true,
    }
  }
  let work = { ..work, start: Caused(host, row.cells), }
  work.through(work => {
    work.starts(Some(host), row.cells)
    work.rules_from_start(timer.steps)
  })
  // It has gone off for this moment, unless the row has nothing to wait for now: then that is kept.
  let there = work.ask(() => work.store.get(host)) is Some(_)
  let waits = there && work.ask(() => @eval.holds(timer.while_, eyes))
  work.finish({
    what: name,
    outcome: Done(ignoring=[]),
    payload: Map([]),
    personal: [],
    same: None,
    looked_at: Map([]),
    received: None,
    fired: if there {
      [{ row: host, timer: name, at: if waits { Some(at) } else { None }, }]
    } else {
      []
    },
    troubles: [],
  })
}

///|
/// Whether the row stands where only an answer of the other kind brings it.
fn stands_against(
  plan : @plan.ProcessPlan,
  row : @plan.Stored,
  completed : Bool,
) -> Bool {
  guard row.cells.get(plan.column) is Some(Text(state)) else { return false }
  let (own, other) = if completed {
    (plan.completed, plan.failed)
  } else {
    (plan.failed, plan.completed)
  }
  brings_to(plan, other).contains(state) &&
  !brings_to(plan, own).contains(state)
}

///|
/// The states these steps bring the row to that has sent the request.
fn brings_to(
  plan : @plan.ProcessPlan,
  steps : Array[@plan.StepPlan],
) -> Array[String] {
  let out = []
  for step in steps {
    guard step.host is At(OwnRow) else { continue }
    for arm in step.arms {
      guard arm.then is Apply(effects) else { continue }
      for effect in effects {
        if effect is Moves(column~, to~, ..) && column == plan.column {
          out.push(to)
        }
      }
    }
  }
  out
}
