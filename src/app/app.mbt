///|
/// Something in the declarations that cannot stand: which kind of mistake, where, and what to do
/// about it.
#derive(Eq, Debug)
pub struct Finding {
  check : String
  at : String
  what : String
}

///|
pub impl Show for Finding with fn output(self, logger) {
  logger.write_string("\{self.check} \{self.at}: \{self.what}")
}

///|
/// The application cannot be opened. All reasons are told, not the first alone.
pub suberror Rejected {
  Rejected(Array[Finding])
}

///|
fn plans(modules : Array[@model.Module]) -> Array[@plan.ModulePlan] {
  @model.plans_of_modules(modules, @kernel.Cap::mint())
}

///|
/// What is wrong with the declarations. It opens nothing and needs no database. Whether it is said which of two rules
/// is first is only looked at where nothing else is wrong.
pub fn check_all(modules : Array[@model.Module]) -> Array[Finding] {
  let plans = plans(modules)
  let found = found_in(modules, plans)
  if found is [_, ..] {
    return found
  }
  unsaid(@meet.judged(@check.program(plans)))
}

///|
/// Of which rules it is not said which is first, though it matters, and which cannot be looked through.
fn unsaid(judged : @meet.Judged) -> Array[Finding] {
  let found : Array[Finding] = judged.asked.map(one => {
    check: "C73.who_is_first",
    at: one.who(),
    what: one.text(),
  })
  for one in judged.put_back {
    found.push({
      check: "C75.puts_back_what_it_read",
      at: one.who(),
      what: one.text(),
    })
  }
  for root in judged.too_many {
    found.push({
      check: "C74.too_many_rules",
      at: root,
      what: "more rules come of it than can be looked through, each counted as often as something causes it. Let fewer rules be caused by what others do",
    })
  }
  found
}

///|
fn found_in(
  modules : Array[@model.Module],
  plans : Array[@plan.ModulePlan],
) -> Array[Finding] {
  let found : Array[Finding] = @check.findings(plans).map(f => {
    check: f.check,
    at: f.at,
    what: f.what,
  })
  // Whose pen it was is not in the plans: two declarations may say the same to the letter.
  for one in @model.forged(modules, @kernel.Cap::mint()) {
    found.push({ check: "C33.forged_pen", at: one.0, what: one.1, })
  }
  found
}

///|
/// What the application does, in words, for whoever reviews it. It is told of declarations that
/// have mistakes too.
pub fn listing(modules : Array[@model.Module]) -> String {
  let plans = plans(modules)
  let judged = if found_in(modules, plans) is [] {
    Some(@meet.judged(@check.program(plans)))
  } else {
    None
  }
  let out = StringBuilder()
  out.write_string(@listing.listing(plans, judged~))
  for kind in @check.remarks(plans) {
    out.write_string("== \{kind.0}\n")
    for f in kind.1 {
      out.write_string("\{f.at}: \{f.what}\n")
    }
  }
  out.to_string()
}

///|
/// An application that was opened.
pub struct App {
  priv cap : @kernel.Cap
  priv engine : @engine.Engine
  priv door : @model.Door
  /// By their names, so that whatever is handed in can be told to be what was opened. An interaction is
  /// here as it was declared, which is what one handed in has to be, and as it is done: with the rules
  /// that were given to it where its module was put together.
  priv asks : Map[String, (@plan.AskPlan, @plan.AskPlan)]
  priv processes : Map[String, @plan.ProcessPlan]
}

///|
/// Checks the declarations and opens the application on this database. An empty one is given its
/// tables; one that is not as the declarations have it is refused and left as it is. What passes every
/// check and is not done by this version of the framework is refused too, and told so.
///
/// The `Door` that comes with it lets callers in. Hand it to the code that signs people in and takes
/// messages from other systems, and to nothing else.
///
/// `settings`, `blobs` and `digest_keys` are what the declarations ask for, no less and no more.
/// `clock`: every moment is taken from it; where it is not given, that of the wall. `take_back`: this
/// version was replaced by another one, and shall come back.
pub async fn App::open(
  modules : Array[@model.Module],
  store~ : Store,
  settings~ : Array[@model.SetTo] = [],
  post_commit~ : Array[PostCommit] = [],
  blobs? : &BlobStore,
  digest_keys~ : Array[(@model.DigestKey, Bytes)] = [],
  clock? : () -> @model.Time,
  take_back~ : Bool = false,
) -> (App, @model.Door) raise Rejected {
  let cap = @kernel.Cap::mint()
  let keys : Map[String, Bytes] = Map([])
  for one in digest_keys {
    let name = one.0.text(cap)
    if keys.contains(name) {
      raise rejected("the digest key \{name} is given twice")
    }
    keys[name] = one.1
  }
  App::open_as(
    modules,
    cap,
    store~,
    settings~,
    post_commit~,
    blobs=_ => blobs,
    digest_keys=_ => keys,
    clock=match clock {
      Some(clock) => () => clock().ms()
      None => () => @env.now().reinterpret_as_int64()
    },
    take_back~,
    in_test=false,
  )
}

///|
/// The same for whoever makes up what the declarations ask for. Only a package of the framework can ask.
/// `blobs` is told whether there are large objects, and `digest_keys` the names of the keys. `both_ways`:
/// see `Engine::open`.
pub async fn App::open_as(
  modules : Array[@model.Module],
  cap : @kernel.Cap,
  store~ : Store,
  settings~ : Array[@model.SetTo],
  post_commit~ : Array[PostCommit],
  blobs~ : (Bool) -> &BlobStore?,
  digest_keys~ : (Array[String]) -> Map[String, Bytes],
  clock~ : () -> Int64,
  take_back~ : Bool,
  in_test~ : Bool,
  both_ways~ : Bool = true,
  new_id? : () -> String,
) -> (App, @model.Door) raise Rejected {
  let plans = @model.plans_of_modules(modules, cap)
  let found = found_in(modules, plans)
  if found is [_, ..] {
    raise Rejected(found)
  }
  let program = @check.program(plans)
  let judged = @meet.judged(program)
  let wrong = unsaid(judged)
  if wrong is [_, ..] &&
    !(in_test &&
    cap.opens_what_is_unsaid() &&
    judged.too_many is [] &&
    !judged.asked.iter().any(one => one.is_against())) {
    raise Rejected(wrong)
  }
  let unwritten : Array[Finding] = @read.unwritten(program, store.dialect()).map(one => {
      check: "open",
      at: one.0,
      what: one.1,
    },
  )
  if unwritten is [_, ..] {
    raise Rejected(unwritten)
  }
  let values : Map[String, @plan.Value] = Map([])
  for one in settings {
    let (name, value) = one.plan(cap)
    if values.contains(name) {
      raise rejected("the setting \{name} is given twice")
    }
    match value {
      Ok(value) => values[name] = value
      Err(wanted) => raise rejected("the setting \{name} is not \{wanted}")
    }
  }
  let holds = holds_blobs(program)
  let blobs = blobs(holds)
  match (blobs, holds) {
    (None, true) =>
      raise rejected(
        "there are large objects, and nowhere to keep them (blobs=)",
      )
    (Some(_), false) =>
      raise rejected("there is a store for large objects, and none is declared")
    _ => ()
  }
  let codes : @code.Codes = Map([])
  for m in modules {
    for key, code in m.codes(cap) {
      codes[key] = code
    }
  }
  let driver = store.driver() catch {
    error => raise rejected(broken_by(@run.stop_of(error)))
  }
  let engine = try {
    let env = @run.Env::new(
      cap,
      driver,
      program,
      clock~,
      blobs~,
      settings=values,
      digest_keys=digest_keys(program.digest_keys),
      in_test~,
    )
    let env = match new_id {
      Some(new_id) => env.numbered(new_id)
      None => env
    }
    @engine.Engine::open(
      env,
      codes,
      post_commit=post_commit.map(p => {
        (p.name, async fn(told) { (p.run)(@model.Dispatched::of(told, cap)) })
      }),
      take_back~,
      both_ways~,
      table=judged.table,
    )
  } catch {
    stop => {
      driver.close() catch {
        _ => ()
      }
      raise rejected(broken_by(stop))
    }
  }
  let door = @model.Door::new(cap)
  let asks : Map[String, (@plan.AskPlan, @plan.AskPlan)] = Map([])
  for m in modules {
    for declared in m.declared(cap) {
      if program.ask(declared.name) is Some(done) {
        asks[declared.name] = (declared, done)
      }
    }
  }
  let app = {
    cap,
    engine,
    door,
    asks,
    processes: Map::from_iter(program.processes.iter().map(p => (p.name, p))),
  }
  (app, door)
}

///|
fn rejected(what : String) -> Rejected {
  Rejected([{ check: "open", at: "App::open", what, }])
}

///|
/// Whether a row or a payload can have a large object in it.
fn holds_blobs(program : @plan.Program) -> Bool {
  let mut found = false
  let look = (ty : @plan.TypePlan) => {
    ty.walk(t => if t is Blob { found = true })
  }
  for e in program.entities {
    e.columns.each(c => look(c.ty))
  }
  for a in program.asks {
    a.items.each(i => look(i.ty))
  }
  found
}

///|
/// Gives the connections back. Nothing can be asked of it afterwards.
pub async fn App::close(self : App) -> Unit {
  self.engine.env.driver.close() catch {
    error => raise meant(error)
  }
}

///|
/// What does the work. Only a package of the framework can ask.
pub fn App::engine(self : App, _cap : @kernel.Cap) -> @engine.Engine {
  self.engine
}
