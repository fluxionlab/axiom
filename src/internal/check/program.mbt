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
/// All that is declared, as it stands: the checks and the listing go by it too, so nothing is taken for
/// granted here.
pub fn declared_in(modules : Array[@plan.ModulePlan]) -> @plan.Program {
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
    derived: [
      ..entities.filter_map(e => e.projects),
      ..modules.map(m => m.derived).flatten(),
    ],
    asks,
    wires: modules.map(m => m.wires).flatten(),
    said: modules.map(m => m.said).flatten(),
    processes,
    timers,
    settings,
    policies: @plan.all_written(modules).policies,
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
