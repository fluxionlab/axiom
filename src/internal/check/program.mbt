///|
/// The whole application, as everything that runs reads it. Only for modules `findings` has nothing
/// against: of two things with one name the first is found, whichever is meant.
pub fn program(modules : Array[@plan.ModulePlan]) -> @plan.Program {
  // What is held is worked out from the declarations, so it need not be in the fingerprint for its own
  // sake; it is, because two kernels that hold other rows for the same declarations do not go together.
  let program = declared_in(modules)
  let roots = @locks.roots(program)
  let program = {
    ..program,
    digest_keys: digest_keys(
      program.asks,
      @plan.all_written(modules).expressions,
    ),
    roots,
    doors: @locks.doors(roots),
  }
  { ..program, fingerprint: fingerprint(program), }
}

///|
/// All that is declared, as it stands: the checks go by it too, so nothing is taken for granted here.
fn declared_in(modules : Array[@plan.ModulePlan]) -> @plan.Program {
  let entities = []
  let limits = []
  let asks = []
  let processes = []
  let timers = []
  let settings = []
  let queries = []
  let waits = []
  let contacts = []
  let mut unfinished : @plan.UnfinishedPlan? = None
  for m in modules {
    for part in m.parts {
      match part {
        Entity(e, l) => {
          entities.push(e)
          limits.push(l)
        }
        Interaction(a) => asks.push(a)
        Process(p) => processes.push(p)
        Timer(t) => timers.push(t)
        Setting(s) => settings.push(s)
        Unfinished(u) => if unfinished is None { unfinished = Some(u) }
        Query(q) => queries.push(q)
        Wait(w) => waits.push(w)
        Contact(c) => contacts.push(c)
      }
    }
  }
  {
    ..@plan.Program::empty(),
    entities,
    limits,
    derived: modules.map(m => m.derived).flatten(),
    asks,
    wires: modules.map(m => m.wires).flatten(),
    processes,
    timers,
    settings,
    policies: policies(queries, asks),
    queries,
    waits,
    unfinished,
    contacts,
    unrecorded: modules.map(m => m.unrecorded.map(u => u.0)).flatten(),
  }
}

///|
/// The same for the same declarations on every target, and another one where anything differs. It covers
/// more than two versions that run side by side have to agree on, the reasons and the names of modules
/// left out: that may refuse a version that would do, and never lets one through that does not.
fn fingerprint(program : @plan.Program) -> String {
  @digest.sha256_hex(
    // Without a depth of its own it would leave out what lies deep.
    @debug.render(
      @debug.Repr({ ..program, fingerprint: "", }),
      max_depth=1_000_000,
    ),
  )
}

///|
/// Those the queries go by, in what they hand over and in the ids they are given, and those that these
/// go by in turn; so for the check of whose row a payload names.
fn policies(
  queries : Array[@plan.QueryPlan],
  asks : Array[@plan.AskPlan],
) -> Array[@plan.PolicyPlan] {
  let out : Array[@plan.PolicyPlan] = []
  fn see(x : @plan.Ast) -> Unit {
    x.walk(part => {
      if part is Beside({ under: Some(under), .. }) {
        for policy in under {
          if !out.contains(policy) {
            out.push(policy)
            see(policy.where_)
          }
        }
      }
    })
  }

  let add = (policy : @plan.PolicyPlan) => {
    if !out.contains(policy) {
      out.push(policy)
      see(policy.where_)
    }
  }
  for q in queries {
    q.under.each(add)
    for arg in q.args {
      arg.visible_by.unwrap_or([]).each(add)
    }
    see(q.where_)
    for show in q.shows {
      if show.what is Told(x, _) {
        see(x)
      }
    }
    match q.order {
      Sorted(sorts) => sorts.each(s => see(s.by))
      Chosen(_, ways) => ways.each(w => w.1.each(s => see(s.by)))
      Nearest(by, to~, ..) => {
        see(by)
        see(to)
      }
    }
  }
  for a in asks {
    for n in a.named() {
      n.whose.ways().each(w => see(w.1))
    }
  }
  out
}

///|
/// The keys digests are made with, by rules and conditions as by decisions, each once.
fn digest_keys(
  asks : Array[@plan.AskPlan],
  written : Array[@plan.WrittenPlan],
) -> Array[String] {
  let out : Array[String] = []
  let add = (name : String) => if !out.contains(name) { out.push(name) }
  for a in asks {
    a.digests.each(add)
  }
  for x in written {
    x.ast.walk(part => if part is Apply(Digest(name), _) { add(name) })
  }
  out.sort_by((a, b) => a.compare(b))
  out
}
