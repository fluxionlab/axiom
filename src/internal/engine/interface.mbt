///|
/// An application that is open.
pub struct Engine {
  env : @run.Env
  tables : @land.Tables
  /// Rung after every commit with the entities it has changed.
  bells : @read.Bells
  priv codes : @code.Codes
  priv index : Index
  /// What the application does with a copy of every dispatch that has written something.
  priv post_commit : Array[(String, async (@code.Told) -> Unit)]
  /// Milliseconds a transaction waits for a connection.
  priv connection_within : Int32
  /// How often something went wrong after a commit and could not even be put among the troubles.
  priv unheard : Ref[Int32]
  priv tally : Tally
  /// In a test: each dispatch is done once more with every layer the other way round.
  priv both_ways : Bool
  /// In a test: what the layers have met with.
  priv notes : Array[String]
  /// In a test: the dispatches that ended with an error, in words.
  priv broke : Array[String]
  /// Test support: what this rule may do is not foreseen.
  priv overlooks : String?
  /// Of which two rules the check at the start asks which is first. In service there are none, for no such application is
  /// opened. `None`: it has not been asked.
  asked : Array[(String, String)]?
}

///|
/// Test support, and only that: an engine that does not foresee what this rule may do, as if the kernel had
/// an error there. It is to be seen that nothing wrong is written then, in service too.
pub fn Engine::overlooking(self : Engine, rule : String) -> Engine {
  { ..self, overlooks: Some(rule), }
}

///|
/// Test support, and only that: the dispatches that have ended with an error since the application was
/// opened, in words, whoever has asked for them. Nothing is kept of them outside a test.
pub fn Engine::broke(self : Engine) -> Array[String] {
  self.broke.copy()
}

///|
/// Test support, and only that: what the layers have met with since the application was opened, in
/// words. Nothing is noted outside a test.
pub fn Engine::layer_notes(self : Engine) -> Array[String] {
  self.notes.copy()
}

///|
fn Engine::note(self : Engine, what : String) -> Unit {
  if self.env.in_test {
    self.notes.push(what)
  }
}

///|
/// How often something went wrong after a commit and could not even be put among the troubles, since
/// the application was opened. The dispatches went through all the same.
pub fn Engine::unheard(self : Engine) -> Int32 {
  self.unheard.val
}

///|
/// Raises when the database is not that of this application, and when a piece of code is missing.
/// `both_ways` counts in a test only: whatever nothing says the order of is done the other way round
/// as well, and has to come to the same. `asked`: what the check at the start has come to, see `Engine`.
pub async fn Engine::open(
  env : @run.Env,
  codes : @code.Codes,
  post_commit~ : Array[(String, async (@code.Told) -> Unit)],
  take_back~ : Bool,
  connection_within~ : Int32 = 10_000,
  both_ways~ : Bool = true,
  asked? : Array[(String, String)],
) -> Engine raise @run.Stop {
  let missing = codes_missing(env.program, codes)
  guard missing is [] else {
    raise Broken("there is no code for \{missing.join(", ")}")
  }
  let tables = @land.Tables::new(env.program, env.driver.dialect())
  tables.open(env, take_back~)
  {
    env,
    tables,
    bells: @read.Bells::new(),
    codes,
    index: Index::new(env.program),
    post_commit: post_commit.copy(),
    connection_within,
    unheard: Ref(0),
    tally: Tally::new(),
    both_ways: env.in_test && both_ways,
    notes: [],
    broke: [],
    overlooks: None,
    asked,
  }
}

///|
/// What the plan leaves to a function, and there is none.
fn codes_missing(program : @plan.Program, codes : @code.Codes) -> Array[String] {
  let out = []
  let there = (key : @plan.CodeKey, what : String) => {
    let right = match (key, codes.get(key)) {
      (Decide(_), Some(Decide(_))) | (Judge(_, _), Some(Judge(_))) => true
      _ => false
    }
    if !right {
      out.push(what)
    }
  }
  for ask in program.asks {
    if ask.decides {
      there(Decide(ask.name), "the decision of \{ask.name}")
    }
  }
  for step in steps_of(program) {
    for arm in step.arms {
      if arm.if_ is Judged(key, _, _, ..) {
        there(key, "a judgement of \{step.name}")
      }
    }
  }
  out
}

///|
/// Every rule there is.
fn steps_of(program : @plan.Program) -> Array[@plan.StepPlan] {
  let out = []
  for a in program.asks {
    out.append(a.steps)
  }
  for w in program.wires {
    out.append(w.steps)
  }
  for p in program.processes {
    out.push(p.lost())
    out.append(p.completed)
    out.append(p.failed)
    if p.late is Rules(completed~, failed~) {
      out.append(completed)
      out.append(failed)
    }
    if p.turned is Rules(completed~, failed~) {
      out.append(completed)
      out.append(failed)
    }
  }
  for t in program.timers {
    out.append(t.steps)
  }
  out
}

///|
/// Test support, and only that: the same application, the same database and connections, with
/// somebody standing beside it. Each dispatch that is to be told apart gets one of its own. `new_id`
/// gives the ids of the rows it makes, so that they are the same however two of them meet.
pub fn Engine::probed(
  self : Engine,
  probe : @run.Probe,
  new_id? : () -> String,
) -> Engine raise @run.Stop {
  let env = self.env.probed(probe)
  {
    ..self,
    env: match new_id {
      Some(new_id) => env.numbered(new_id)
      None => env
    },
  }
}

///|
/// A query of the application within its transaction: what `Tx::ask` calls.
pub async fn ask(
  run : Run,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> @read.Page raise @run.Stop {
  let (engine, args) = (run.engine, copied_cells(args))
  run.does("a query", () => {
    let (page, looks) = @read.ask_in(
      run.held.tx(),
      engine.env,
      engine.tables,
      by,
      query,
      args,
    )
    run.looks.append(looks)
    page
  })
}

///|
/// Test support, and only that: one row, in whatever state, without a rule, a request or a record of
/// a look. Its type, references, keys and checks are made sure of all the same, computed
/// columns are worked out, here and in the rows above, and it goes through `land` with an event
/// whose cause is `Seed`.
pub async fn seed(
  engine : Engine,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Unit raise @run.Stop {
  attempts(engine, alone=true, run => {
    let work = Work::new(
      run,
      { root: Seed, nodes: [], rows: [], keys: [], },
      None,
      event => Given("", event, Map([])),
      Map([]),
      run.memory.since,
      None,
    )
    work.take_now()
    ignore(
      work.insert(
        row.entity,
        cells,
        { rule: "seed", node: 0, step: 0, branch: Decided, effect: 0, },
        id=row.id,
      ),
    )
    // What a state asks of whoever comes into it held then, and need not hold any more.
    work.entered.clear()
    work.queue.clear()
    ignore(
      work.finish({
        what: "seed",
        outcome: Done(ignoring=[]),
        payload: Map([]),
        personal: [],
        same: None,
        looked_at: Map([]),
        received: None,
        fired: [],
        troubles: [],
      }),
    )
  }) catch {
    error => raise @run.Stop::from(error, at="a seed")
  }
}
