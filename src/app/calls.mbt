// What an application calls once it is open.

///|
/// What an error means to an application: refusals are for whoever called, all else is for whoever looks
/// after it. What the application itself has raised goes through as it is.
fn meant(error : Error) -> Error {
  match error {
    @run.Stop::Refused(why, at=_, about~) =>
      @model.Refused::Refused(
        code=why.code,
        about=about.map(a => { field: a.field, rule: a.rule, limit: a.limit, }),
      )
    @run.Stop::Again(why) => Broken::Broken(broken_by(Again(why)))
    @run.Stop::Broken(why) => Broken::Broken(why)
    @run.Stop::Outdated => Broken::Broken(broken_by(Outdated))
    @code.Misused(why) => Broken::Broken(why)
    error => error
  }
}

///|
fn broken_by(stop : @run.Stop) -> String {
  match stop {
    Refused(why, at~, ..) => "\{at} was refused: \{why.code}"
    Again(why) => "it could not be done now: \{why}"
    Broken(why) => why
    Outdated =>
      "another version of the application has taken the database over (take_back=)"
  }
}

///|
/// Runs it with the errors an application is told.
async fn[T] told(f : async () -> T) -> T {
  f() catch {
    error => raise meant(error)
  }
}

///|
/// Who calls. Nobody whom another application let in: his row would be looked for here.
fn[U] App::caller(self : App, by : @model.By[U]) -> @plan.ByPlan raise {
  guard by.came_through(self.door, self.cap) else {
    raise Broken::Broken(
      "this caller came in by the door of another application",
    )
  }
  by.plan(self.cap)
}

///|
/// Nothing is done that was not checked when the application was opened, be it that a module was not
/// given to `App::open`. All that the interaction says itself has to be what the application was opened
/// with. The rules given to it by `Wiring::when_asked` it does not know of: they are in what is handed
/// back, and no part of what is compared.
fn[I, S, U] App::known(
  self : App,
  interaction : @model.Interaction[I, S, U],
) -> @plan.AskPlan raise {
  let plan = interaction.plan(self.cap)
  guard self.asks.get(plan.name) is Some((declared, done)) &&
    (physical_equal(declared, plan) || declared == plan) else {
    raise Broken::Broken(
      "\{plan.name} is not among the interactions the application was opened with",
    )
  }
  done
}

///|
fn[E, P] App::known_process(
  self : App,
  process : @model.Process[E, P],
) -> @plan.ProcessPlan raise {
  let plan = process.plan(self.cap)
  guard self.processes.get(plan.name) is Some(known) &&
    (physical_equal(known, plan) || known == plan) else {
    raise Broken::Broken(
      "\{plan.name} is not among the processes the application was opened with",
    )
  }
  known
}

///|
fn[I, S, U] App::done(
  self : App,
  interaction : @model.Interaction[I, S, U],
  outcome : @run.Outcome,
) -> Done[S] raise {
  let state : @plan.Value? = match outcome.result {
    Some((_, Some(state))) => Some(Text(state))
    _ => None
  }
  {
    result: interaction.told(state, self.cap),
    replayed: outcome.replayed,
    changed: outcome.event is Some(_),
    cap: self.cap,
    born: outcome.born,
    given: outcome.given,
    of: outcome.result.map(r => r.0.entity),
    versions: outcome.versions,
  }
}

///|
/// Does what this interaction is for, or nothing: then it raises `Refused` with a code for whoever
/// calls, or `Broken`. `seen`: for each item with `seen=true` the version he has looked at, as in
/// `seen=[pay.f.order.looked_at(version)]`.
///
/// What another system reports (`once=reported(..)`) is written down first and is not lost from then on.
/// Where something reported before it is not done yet it is refused with `kept_waiting`, and is done
/// when that is.
pub async fn[I, S, U] App::dispatch(
  self : App,
  interaction : @model.Interaction[I, S, U],
  by~ : @model.By[U],
  cells : Array[@model.Cell[@model.Plain, @model.Plain, I]],
  seen~ : Array[@model.Looked[I]] = [],
) -> Done[S] {
  told(() => {
    let caller = self.caller(by)
    let plan = self.known(interaction)
    let cells = interaction.payload(cells, self.cap)
    let seen = interaction.looked(seen, self.cap)
    let outcome = if plan.once is Some(Reported(_, ..)) {
      if !seen.is_empty() {
        raise Broken::Broken(
          "\{plan.name} is reported by another system, which has looked at no version",
        )
      }
      concluded(
        @outside.receive(
          self.engine,
          Reported(interaction=plan.name, by=caller, cells~),
        ),
        plan.name,
      )
    } else {
      @engine.dispatch(
        self.engine,
        Asked(interaction=plan.name, by=caller, cells~, seen~),
      )
    }
    self.done(interaction, outcome)
  })
}

///|
/// What became of something that is kept whatever becomes of it.
fn concluded(
  heard : @outside.Heard,
  at : String,
) -> @run.Outcome raise @run.Stop {
  match heard {
    Done(outcome) => outcome
    Refused(why) => raise Refused(why, at~, about=None)
    Waiting => raise Refused({ code: "kept_waiting", }, at~, about=None)
  }
}

///|
/// What the other side of a process tells later, in a message of its own. `key` is that of `Sending`. It
/// is written down first and is not lost from then on; the same one told again changes nothing.
pub async fn[E, P, U] App::answered(
  self : App,
  process : @model.Process[E, P],
  by~ : @model.By[U],
  key~ : String,
  reply : @model.Reply[P],
) -> Unit {
  told(() => {
    let caller = self.caller(by)
    let plan = self.known_process(process)
    let heard = @outside.receive(
      self.engine,
      Answered(
        process=plan.name,
        by=caller,
        key~,
        reply.plan(plan.name, self.cap),
      ),
    )
    ignore(concluded(heard, plan.name))
  })
}

///|
/// The rows of a query this caller sees, a page of them. `after`: where the page before it has ended.
/// `at_most`: fewer than the query says; more is an error.
pub async fn[Q, U] App::ask(
  self : App,
  query : @model.Query[Q],
  by~ : @model.By[U],
  args : Array[@model.Cell[@model.Plain, @model.Plain, Q]],
  after? : Cursor,
  at_most? : Int32,
) -> Page[Q] {
  told(() => {
    let caller = self.caller(by)
    let page = @read.ask(
      self.engine.env,
      self.engine.tables,
      caller,
      query.plan(self.cap),
      query.args(args, self.cap),
      after=after.map(c => c.text),
      at_most?,
    )
    self.page(query, page)
  })
}

///|
fn[Q] App::page(
  self : App,
  query : @model.Query[Q],
  page : @read.Page,
) -> Page[Q] {
  {
    rows: page.rows.map(r => self.got(query, r)),
    next: page.next.map(text => { text, }),
  }
}

///|
fn[Q] App::got(
  self : App,
  query : @model.Query[Q],
  row : @read.Seen,
) -> @model.Got[Q] {
  let values : Map[String, @plan.Value] = Map([])
  for i, show in query.plan(self.cap).shows {
    let some = show.what is Column(_, if_visible=true)
    values[show.name] = match row.shows[i] {
      Value(value) => if some { Many([value]) } else { value }
      Hidden => Many([])
    }
  }
  query.got(values, self.cap)
}

///|
/// How many rows of it this caller sees, however many a page may have.
pub async fn[Q, U] App::count(
  self : App,
  query : @model.Query[Q],
  by~ : @model.By[U],
  args : Array[@model.Cell[@model.Plain, @model.Plain, Q]],
) -> Int32 {
  told(() => {
    @read.count(
      self.engine.env,
      self.engine.tables,
      self.caller(by),
      query.plan(self.cap),
      query.args(args, self.cap),
    )
  })
}

///|
/// Waits so many milliseconds for the row to come to what the wait says. `NotYet` is not that it came to
/// nothing: it is still under way, and he may wait again.
pub async fn[Q, U] App::wait(
  self : App,
  wait : @model.Wait[Q],
  by~ : @model.By[U],
  args : Array[@model.Cell[@model.Plain, @model.Plain, Q]],
  within_ms~ : Int64,
) -> @model.Waited[Q] {
  told(() => {
    let waited = @read.wait(
      self.engine.env,
      self.engine.tables,
      self.engine.bells,
      self.caller(by),
      wait.plan(self.cap),
      wait.query.args(args, self.cap),
      within=within_ms,
    )
    match waited {
      Ready(row) => Ready(self.got(wait.query, row))
      NotYet(row) => NotYet(self.got(wait.query, row))
      NotThere => NotThere
    }
  })
}

///|
/// The content of the large object the query shows here, of its first row. Everything is made sure of
/// again, and put on record again.
#warnings("-unused_trait_bound")
pub async fn[Q, U, T : @model.HasBlob] App::content(
  self : App,
  query : @model.Query[Q],
  by~ : @model.By[U],
  args : Array[@model.Cell[@model.Plain, @model.Plain, Q]],
  shown : @model.Field[Q, T, @model.Shown],
) -> Content {
  told(() => {
    let content = @read.content(
      self.engine.env,
      self.engine.tables,
      self.caller(by),
      query.plan(self.cap),
      query.args(args, self.cap),
      show=shown.shown(self.cap),
    )
    match content {
      Bytes(body) => Bytes(body)
      NoRow => NoRow
      NoContent => NoContent
      Hidden => Hidden
      Erased => Erased
    }
  })
}

///|
/// Hands in a large object. Only he can put it into a payload.
pub async fn[U] App::put(
  self : App,
  by~ : @model.By[U],
  body : Bytes,
  media_type~ : String,
) -> @model.Blob {
  told(() => {
    let owner = match self.caller(by).layers {
      [first, ..] => Some(@land.Owner::{ kind: first.of, id: first.id, })
      [] => None
    }
    let value = @land.put_blob(
      self.engine.env,
      self.engine.tables,
      by=owner,
      media=media_type,
      body,
    )
    @model.Blob::of(value, self.cap)
  })
}

///|
/// Runs `f`, from its start again when the database asks for that, and commits what it has done.
/// Whatever is refused or fails in it undoes all of it, also where `f` catches the error. What it holds
/// nobody else can change until it ends: it takes no longer than `within`, or comes to nothing.
///
/// `f` may run several times: whenever a lock is not to be had, the connection is lost before the commit, or the
/// database finds that two transactions cannot both go on, all it has done is undone and it runs from its start.
/// So nothing in it may have an effect outside the database: no mail, no call to another system, nothing
/// written down elsewhere. What it gives back is that of the last time.
pub async fn[U, T] App::transaction(
  self : App,
  by~ : @model.By[U],
  within~ : @model.Span,
  f : async (Tx[U]) -> T,
) -> T {
  told(() => {
    ignore(self.caller(by))
    @engine.together(self.engine, within=within.ms(), run => {
      f({ app: self, run, by, })
    })
  })
}

///|
/// The same as `App::dispatch`, within the transaction: it sees what was done before it, and nobody else
/// does yet. What another system reports is not done here.
pub async fn[I, S, U] Tx::dispatch(
  self : Tx[U],
  interaction : @model.Interaction[I, S, U],
  cells : Array[@model.Cell[@model.Plain, @model.Plain, I]],
  seen~ : Array[@model.Looked[I]] = [],
) -> Done[S] {
  told(() => {
    let plan = self.app.known(interaction)
    let cells = interaction.payload(cells, self.app.cap)
    let seen = interaction.looked(seen, self.app.cap)
    if plan.once is Some(Reported(_, ..)) {
      raise Broken::Broken(
        "\{plan.name} is reported by another system, and that is done by itself, not in a transaction of the application",
      )
    }
    let outcome = @engine.step(
      self.run,
      Asked(interaction=plan.name, by=self.by.plan(self.app.cap), cells~, seen~),
    )
    self.app.done(interaction, outcome)
  })
}

///|
/// The first page of a query, within the transaction. Nothing it reads is held: what hangs on it belongs
/// into a rule.
pub async fn[Q, U] Tx::ask(
  self : Tx[U],
  query : @model.Query[Q],
  args : Array[@model.Cell[@model.Plain, @model.Plain, Q]],
) -> Page[Q] {
  told(() => {
    let page = @engine.ask(
      self.run,
      self.by.plan(self.app.cap),
      query.plan(self.app.cap),
      query.args(args, self.app.cap),
    )
    self.app.page(query, page)
  })
}

///|
/// Does what falls due, what was received and what is to be sent, and takes large objects away,
/// until `halt` is asked; then gives back the leases on what was not sent and returns. Nothing of
/// this happens unless some process runs it. `name` tells the leases of one process from those of
/// another. `handlers`: one for every process that was declared.
pub async fn App::run_loops(
  self : App,
  name~ : String,
  handlers~ : Array[@model.Handler] = [],
  halt~ : Halt,
) -> Unit raise Rejected {
  let run = async fn() raise @run.Stop {
    @outside.Worker::new(
      self.engine,
      name~,
      handlers.map(h => h.code(self.cap)),
    ).run(halt.halt)
  }
  run() catch {
    stop =>
      raise Rejected([
        { check: "run", at: "App::run_loops", what: broken_by(stop), },
      ])
  }
}

///|
/// What came to nothing and waits for somebody. Who may ask is said by `unfinished_seen_by`.
pub async fn[U] App::unfinished(
  self : App,
  by~ : @model.By[U],
) -> Array[Leftover] {
  told(() => {
    @outside.leftovers(self.engine, by=self.caller(by)).map(one => {
      id: one.id,
      at: one.at,
      row: one.row.map(r => (r.entity, r.id)),
      since: @model.at_ms(one.since),
      why: one.why,
      personal: one.of_nobody,
    })
  })
}

///|
/// Tries it again now.
pub async fn[U] App::try_again(
  self : App,
  by~ : @model.By[U],
  leftover : Leftover,
) -> Unit {
  told(() => {
    let heard = @outside.try_again(self.engine, by=self.caller(by), leftover.id)
    ignore(concluded(heard, leftover.at))
  })
}

///|
/// Nothing more is done about it, and why. What is kept of it says so where no reason is given.
pub async fn[U] App::close_leftover(
  self : App,
  by~ : @model.By[U],
  leftover : Leftover,
  why~ : String = "",
) -> Unit {
  told(() => @outside.close(self.engine, by=self.caller(by), leftover.id, why~))
}

///|
/// The same for the package an application is tested with.
pub fn public_of(error : Error, _cap : @kernel.Cap) -> Error {
  meant(error)
}

///|
pub fn rejected_by(stop : @run.Stop, _cap : @kernel.Cap) -> Rejected {
  rejected(broken_by(stop))
}
