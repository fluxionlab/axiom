///|
/// The inner layer: one dispatch, from who is admitted to what is landed, in the transaction of the
/// run. It neither begins nor commits, and it does not try again. The next `step` of the same run
/// reads what this one has landed.
///
/// A row a decision asks for that is not held yet is held there and then. Where something has changed that was
/// read before it was held, `dispatch` on PostgreSQL ends there: that is `Again`, and the next attempt holds all
/// of it from its beginning. In `together` this function begins anew by itself in the same transaction, with
/// every lock kept.
///
/// One that is asked for while another is under way waits for its turn. `Broken` when the run is
/// spent or over, when there is no `RootPlan` for the cause, and for `Reported` in a run of
/// `together`.
pub async fn step(
  run : Run,
  cause : @run.Cause,
) -> @run.Outcome raise @run.Stop {
  let cause = copied_cause(cause)
  run.does("a dispatch", () => one(run, cause))
}

///|
/// One dispatch, begun again in the same transaction where that is allowed.
async fn one(run : Run, cause : @run.Cause) -> @run.Outcome {
  let ids = run.ids
  run.numbers.clear()
  run.births.clear()
  for ;; {
    let known = run.memory.known.weight()
    return in_hand(run, cause) catch {
      Anew(why) => {
        run.memory.known.also(run.held.known())
        run.memory.unforeseen = None
        run.lacks = None
        if run.alone && run.held.tx().dialect() is Postgres {
          run.memory.more = true
          raise @run.Stop::Again(why)
        }
        guard run.memory.known.weight() > known else {
          raise @run.Stop::Broken(
            "it began again to hold more, and knew of nothing more: \{why}",
          )
        }
        tell(run.engine.env, Again(why))
        run.ids = ids
        run.births.clear()
        continue
      }
      error => raise error
    }
  }
}

///|
/// Whatever comes of it, an answer, a refusal or an error, only counts if all that it has gone by was held.
async fn in_hand(run : Run, cause : @run.Cause) -> @run.Outcome {
  let done : Result[@run.Outcome, Error] = Ok(go(run, cause)) catch {
    error => Err(error)
  }
  run.nothing_lacks()
  match done {
    Ok(done) => done
    Err(error) => raise error
  }
}

///|
/// The version and the last event of the rows that are written, as they were read under their locks.
fn Work::standing(
  self : Work,
  writes : Array[@land.Write],
) -> Map[@plan.RowKey, (Int64, String)] {
  let out : Map[@plan.RowKey, (Int64, String)] = Map([])
  for write in writes {
    if write is (Changed(key, ..) | Removed(key, ..)) &&
      self.store.base.get(key) is Some(Some(row)) {
      out[key] = (row.version.to_int64(), row.event)
    }
  }
  out
}

///|
async fn go(run : Run, cause : @run.Cause) -> @run.Outcome {
  // Whoever has a row is asked for at once with it.
  if run.alone &&
    !(cause is (Asked(by~, ..) | Reported(by~, ..)) && by.layers is [_, ..]) {
    let engine = run.engine
    let tx = run.held.tx()
    engine.tables.still_current(engine.env, tx, locked=tx.dialect() is Postgres)
  }
  match cause {
    Asked(interaction~, by~, cells~, seen~) =>
      asked(run, interaction, by, cells, seen, None, None)
    Reported(received~, interaction~, by~, cells~) => {
      guard run.alone else {
        raise @run.Stop::Broken(
          "what another system reports is done by itself, not in a transaction of the application",
        )
      }
      asked(run, interaction, by, cells, Map([]), Some(received), None)
    }
    Answered(received~, process~, host~, against~, answer) =>
      answered(run, received, process, host, against, answer)
    Due(timer~, host~, at~) => due(run, timer, host, at)
  }
}

///|
fn Work::new(
  run : Run,
  root : @plan.RootPlan,
  by : @plan.ByPlan?,
  start : (String) -> At,
  answer : @plan.Cells,
  received : Int64,
  dry : @hold.Wanted?,
) -> Work {
  let event = run.new_id()
  {
    run,
    root,
    by,
    event,
    start: start(event),
    answer,
    received,
    store: Store::new(run.engine.tables, run.engine.env.program),
    locked: Map([]),
    read: Map([]),
    chosen: Map([]),
    choosing: None,
    settings: Map([]),
    now: None,
    now_used: false,
    now_with: 0,
    settled: false,
    told_of: Map([]),
    quiet: 0,
    dry,
    queue: [],
    entered: [],
    made: Shared::new(),
    come_upon: [],
    origins: Map([]),
    swept: [],
    first_steps: [],
    layer: 0,
    call: None,
    ledger: Ledger::new(),
    handed_over: None,
    old_births: Map([]),
    old_received: Map([]),
    asked: None,
    decided_from: 0,
    tied: Map([]),
    coming: [],
    coming_as: Map([]),
    coming_with: ByValue::new(),
    coming_by: Map([]),
    cut_short: false,
    since: None,
    makers: Map([]),
    turning: Map([]),
    turning_as: ByValue::new(),
    told: 0,
    ops: None,
    reached: Shared::new(),
    met: false,
    host: None,
    gated: 0,
    passed: [],
    told_of_new: None,
    went_by: Map([]),
    came_in: Map([]),
    anyway: Map([]),
  }
}

///|
/// All it can do and has to hold. Without it nothing is held, and nothing is done.
fn plan_of(run : Run, root : @plan.RootKey) -> @plan.RootPlan raise @run.Stop {
  guard run.engine.env.program.root(root) is Some(plan) else {
    raise Broken("there is no plan of what \{@debug.to_string(root)} holds")
  }
  plan
}

///|
async fn asked(
  run : Run,
  interaction : String,
  by : @plan.ByPlan,
  cells : @plan.Cells,
  seen : Map[String, String],
  received : String?,
  dry : @hold.Wanted?,
) -> @run.Outcome {
  let env = run.engine.env
  let tables = run.engine.tables
  let tx = run.held.tx()
  guard env.program.ask(interaction) is Some(ask) else {
    raise @run.Stop::Broken("there is no interaction \{interaction}")
  }
  let cells = filled(ask.items, cells)
  let root = plan_of(run, Asked(interaction))
  let at = match received {
    None => run.memory.since
    Some(id) => {
      guard @land.received(tx, tables, id) is Some(report) else {
        raise @run.Stop::Broken("there is nothing received under that id")
      }
      report.at
    }
  }
  let work = Work::new(
    run,
    root,
    Some(by),
    event => Given(interaction, event, cells),
    Map([]),
    at,
    dry,
  )
  let same = same_of(env, ask, by, cells)
  // The same key, and something else said with it.
  let no_other = (past : @land.PastAnswer, at : String) => {
    guard past.payload_digest == same.map(s => s.digest) else {
      raise @run.Stop::Refused({ code: "replay_mismatch", }, at~, about=None)
    }
  }
  let past = async fn() -> @land.PastAnswer? {
    match same {
      Some(same) => @land.answer_by_once(tx, tables, same.key)
      None => None
    }
  }
  let door = @read.admission_beside(
    tx,
    env,
    tables,
    by,
    ask.who,
    now=(env.clock)(),
    once_key?=same.map(s => s.key),
  )
  if door.refused is Some(error) {
    // It was done when he was still let in. That much he may know, and no more.
    let past = match door.past {
      Some(past) => past
      None => past()
    }
    if past is Some(past) {
      no_other(past, interaction)
      raise already_done(interaction)
    }
    raise error
  }
  let told_again = (past : @land.PastAnswer) => @run.Outcome::{
    event: Some(past.event),
    result: past.result,
    given: None,
    versions: Map([]),
    born: past.born,
    replayed: true,
    nowhere: false,
  }
  // Told once more after it has been done, it is known by what it was received as. What is personal in
  // it need not be there any more, neither to be looked at nor to be known by.
  if received is Some(id) && has_ended(run, id) {
    return match @land.answer_of_received(tx, tables, id) {
      Some(past) => told_again(past)
      None =>
        {
          event: None,
          result: None,
          given: None,
          versions: Map([]),
          born: [],
          replayed: true,
          nowhere: false,
        }
    }
  }
  work.payload_holds(
    interaction,
    ask.items,
    ask.checks,
    cells,
    kept=received is Some(_),
  )
  let looked_at = versions_told(interaction, ask.items, cells, seen)
  if same is Some(same) {
    // It is done, and nothing about that changes any more: nobody has to be waited for. That he is let in
    // and that it was done were so at one moment.
    if door.past is Some(Some(past)) {
      no_other(past, interaction)
      return told_again(past)
    }
    if dry is None {
      let wanted = @hold.Wanted::new()
      for i, line in root.keys {
        if line.key is Once {
          let spot = @plan.Spot::Key(root.root, i)
          if !work.left_out(spot) {
            wanted.first(same.key, spot)
          }
        }
      }
      @hold.take(env, run.held, wanted)
    }
    if past() is Some(past) {
      no_other(past, interaction)
      // Whether he is still let in is asked after what he will be told was read: at that moment both
      // were so.
      @read.admit(tx, env, tables, by, ask.who, now=(env.clock)()) catch {
        Refused(_, ..) => raise already_done(interaction)
        error => raise error
      }
      return told_again(past)
    }
  }
  // Somebody else may have ended it while this one waited for the key.
  if received is Some(id) && dry is None && has_ended(run, id) {
    return {
      event: None,
      result: None,
      given: None,
      versions: Map([]),
      born: [],
      replayed: true,
      nowhere: false,
    }
  }
  work.blobs_hold(interaction, ask.items, cells)
  let start : Stand = { event: work.start, was: Some(work.start), }
  work.settle(start)
  work.take_now()
  let now = work.now.unwrap_or(at)
  work.caller_is_held(by)
  // What was found before the locks may be so no longer.
  @read.admit(tx, env, tables, by, ask.who, now~)
  work.whose(ask, by, cells, now)
  work.rows_are_there(ask, cells)
  for key, version in looked_at {
    guard work.ask(() => work.store.get(key)) is Some(row) &&
      row.version == version else {
      let item = ask.items
        .iter()
        .find_first(i => i.seen && cells.get(i.name) == Some(Text(key.id)))
      raise @run.Stop::Refused(
        { code: "stale_version", },
        at="\{interaction}.\{item.map_or("", i => i.name)}",
        about=None,
      )
    }
  }
  work.checks_hold(interaction, ask.items, ask.checks, cells)
  work.through(work => {
    for need in ask.needs {
      work.needs(need, start, interaction)
    }
    work.starts(None, cells)
    if ask.decides {
      work.decide(ask, cells)
    }
    work.rules_from_start(ask.steps)
  })
  let personal = work.personal_of(ask, cells)
  let payload : @plan.Cells = Map([])
  for item in ask.items {
    payload[item.name] = masked(item.ty, cells.get(item.name).unwrap_or(Null))
  }
  work.finish({
    what: interaction,
    outcome: ask.outcome,
    payload,
    personal,
    same,
    looked_at,
    received,
    fired: [],
    troubles: [],
  })
}

///|
/// Every row the payload names is his, or whatever else is asked of it. A row that is found on the
/// way by neither an id nor a reference is known only now: it is held, and then all is asked again.
async fn Work::whose(
  self : Work,
  ask : @plan.AskPlan,
  by : @plan.ByPlan,
  cells : @plan.Cells,
  now : Int64,
) -> Unit {
  let env = self.run.engine.env
  for _ in 0..<most_rounds {
    let all = @read.whose(
      self.tx(),
      env,
      self.store.tables,
      by,
      ask,
      cells,
      now~,
    )
    self.tied.clear()
    for named in all {
      self.tied.get_or_init(named.at, () => []).append(named.over)
    }
    let wanted = self.ask(() => self.collect(_ => [], hint=false, only=on_reads))
    if wanted.weight() > 0 {
      self.hold(wanted)
      if self.dry is None {
        continue
      }
    }
    self.ask(() => {
      for named in all {
        self.look(There(named.row))
        for row in named.over {
          self.look(There(row))
        }
      }
    })
    return
  }
  raise @run.Stop::Again("whose a row is went by another row each time")
}

///|
/// What it all starts from is the first to cause rules.
fn Work::starts(self : Work, row : @plan.RowKey?, cells : @plan.Cells) -> Unit {
  self.queue.push({ node: 0, kind: Start, row, cells, })
}

///|
/// The rules of the payload, the answer or the timer itself, then those of all that was handed over.
async fn Work::rules_from_start(
  self : Work,
  steps : Array[@plan.StepPlan],
) -> Unit {
  self.first_steps = steps
  self.decided_rows_count()
  self.watches_what_it_went_by()
  self.ledger.totals.clear()
  self.ledger.lines.clear()
  self.layers()
}

///|
/// What has to hold before the decision, of the row it speaks of.
async fn Work::needs(
  self : Work,
  need : @plan.NeedPlan,
  start : Stand,
  at : String,
) -> Unit {
  let eyes = self.eyes(event=start.event)
  let entity = need.entity
  let otherwise = (then : @plan.ThenPlan) => {
    if then is Refuse(plan) {
      raise @run.Stop::Refused(plan, at~, about=None)
    }
  }
  let by_id = async fn(id : @plan.Value, missing : @plan.ThenPlan?) -> String? {
    if id is Text(id) && self.ask(() => eyes.there({ entity, id, })) {
      Some(id)
    } else {
      guard missing is Some(missing) else {
        raise self.not_there(at, entity, id)
      }
      otherwise(missing)
      None
    }
  }
  let found = match need.find {
    ById(ast, missing~) =>
      by_id(self.ask(() => @eval.value(ast, eyes)), missing)
    ByMaybe(ast, none~, missing~) =>
      match self.ask(() => @eval.value(ast, eyes)) {
        Null => {
          otherwise(none)
          None
        }
        id => by_id(id, missing)
      }
    ByKey(key~, cells, missing~) => {
      let of = self.ask(() => self.cells(entity, cells, eyes))
      match self.with_key(entity, key, of, at) {
        Some(id) => Some(id)
        None => {
          otherwise(missing)
          None
        }
      }
    }
    OrBorn(key=_, _, rest=_) | OwnRow =>
      raise @run.Stop::Broken("\{at}: a need cannot find its row that way")
  }
  if found is Some(id) {
    let eyes = on(eyes, { row: Row({ entity, id, }), newborn: false, })
    let ledger = self.ledger
    let gone_by = []
    ledger.basing = Some(gone_by)
    let yes = {
      defer {
        ledger.basing = None
      }
      self.ask(() => @eval.holds(need.cond, eyes))
    }
    guard yes else { raise @run.Stop::Refused(need.or_refuse, at~, about=None) }
    for one in gone_by {
      ledger.bases.push({
        at: one.0,
        value: one.1,
        why: need.as_read,
        batch: None,
      })
    }
  }
}

///|
/// What is known of the dispatch besides what it has done to the rows.
priv struct Ending {
  what : String
  outcome : @plan.OutcomePlan
  payload : @plan.Cells
  personal : Array[@land.PersonalItem]
  same : Same?
  /// The versions he has said he had looked at, and that were compared.
  looked_at : Map[@plan.RowKey, Int32]
  received : String?
  fired : Array[@land.Fired]
  troubles : Array[@land.Trouble]
}

///|
/// What is left to do when no rule is left: erase whom it erases, leave out what is of those who were, make sure that everything holds, and
/// land it.
async fn Work::finish(self : Work, ending : Ending) -> @run.Outcome {
  let run = self.run
  run.whose.layer = -1
  let env = run.engine.env
  let erased = self.erase()
  let whose = self.forget(erased)
  self.account()
  // That something is erased may make it one of a set, and what is left to ask is asked after this.
  self.watches_its_sets(over=true)
  self.close()
  self.has_asked_for_what_is_so()
  let result = self.result_of(ending)
  let outcome : @run.Outcome = {
    event: None,
    result,
    given: None,
    versions: ending.looked_at,
    born: self.made.keys().collect(),
    replayed: false,
    nowhere: false,
  }
  let requests = self.requests()
  let writes = self.writes()
  if self.dry is Some(dry) {
    ignore(run.engine.tables.wants_apart(writes, dry))
    return outcome
  }
  self.numbers_settle()
  let fired = ending.fired.copy()
  fired.append(self.silenced(ending.fired))
  if writes is [] &&
    requests is [] &&
    erased is [] &&
    ending.same is None &&
    ending.received is None &&
    fired is [] &&
    ending.troubles is [] {
    return self.gives_back(ending, outcome)
  }
  self.holds_what_it_writes(writes, fired)
  let now = self.now.unwrap_or(self.received)
  tell(env, BeforeLanding)
  let landed = @land.land(
    env,
    run.engine.tables,
    {
      held: run.held,
      event: {
        id: self.event,
        cause: self.root.root,
        layers: match self.by {
          Some(by) => by.layers.map(l => @land.Owner::{ kind: l.of, id: l.id, })
          None => []
        },
        from: None,
        received_at: self.received,
        done_at: now,
        payload: ending.payload,
        received: ending.received,
        result,
        settings: self.settings,
        once_key: ending.same.map(s => s.key),
        payload_digest: ending.same.map(s => s.digest),
      },
      writes,
      whose,
      births: self.births(),
      personal: ending.personal,
      requests,
      concludes: ending.received.map(id => (id, @land.Conclusion::Done)),
      erased,
      troubles: ending.troubles,
      fired,
    },
    standing=self.standing(writes),
    last=run.alone,
  )
  self.is_so_in_the_database()
  tell(env, AfterLanding)
  let versions = ending.looked_at.copy()
  let wrote = (key : @plan.RowKey) => {
    landed.wrote.iter().find_first(w => w.row == key).map(w => w.version)
  }
  for write in writes {
    let key = match write {
      Born(key, ..) => {
        versions[key] = wrote(key).unwrap_or(1)
        key
      }
      Changed(key, ..) => {
        if versions.contains(key) && wrote(key) is Some(version) {
          versions[key] = version
        }
        key
      }
      Removed(key, ..) => {
        versions.remove(key)
        key
      }
    }
    run.changed[key.entity] = ()
  }
  if writes is [_, ..] {
    let told = self.told_of(ending.what)
    for one in run.engine.post_commit {
      let (name, f) = one
      run.after_commit(async fn() {
        f(told) catch {
          _ => trouble(run.engine, "post_commit", name)
        }
      })
    }
  }
  { ..outcome, event: Some(self.event), versions, }
}

///|
/// The answer: the state of the one row the interaction is about.
async fn Work::result_of(
  self : Work,
  ending : Ending,
) -> (@plan.RowKey, String?)? {
  let (entity, column, tells_old) = match ending.outcome {
    StateOf(entity~, column~) => (entity, column, true)
    StateOrNumber(entity~, column~) => (entity, column, false)
    Done => return None
  }
  let rows = []
  for key, _ in self.made {
    if key.entity == entity {
      rows.push(key)
    }
  }
  for key in self.come_upon {
    if key.entity == entity && !rows.contains(key) {
      rows.push(key)
    }
  }
  guard rows is [key] else {
    raise @run.Stop::Broken(
      "\{ending.what} answers with the state of the \{entity} it makes, and has made \{rows.length()}",
    )
  }
  if self.come_upon.contains(key) && !tells_old {
    // What it is like now is told where nothing is written: see `gives_back`.
    return Some((key, None))
  }
  match self.ask(() => self.store.get(key)) {
    Some({ cells, .. }) if cells.get(column) is Some(Text(state)) =>
      Some((key, Some(state)))
    _ => raise @run.Stop::Broken("\{entity}.\{column} is not a state")
  }
}

///|
fn already_done(at : String) -> @run.Stop {
  Refused({ code: "already_done", }, at~, about=None)
}
