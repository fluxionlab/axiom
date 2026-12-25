///|
/// The whole application, as everything that runs reads it. Only for modules `findings` has nothing
/// against: of two things with one name the first is found, whichever is meant.
///
/// `roots` and `doors` are empty so far. The engine finds nothing there that a dispatch has to hold, and
/// does none for that reason.
pub fn program(modules : Array[@plan.ModulePlan]) -> @plan.Program {
  let entities = []
  let limits = []
  let asks = []
  let processes = []
  let timers = []
  let settings = []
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
      }
    }
  }
  let program : @plan.Program = {
    ..@plan.Program::empty(),
    entities,
    limits,
    derived: modules.map(m => m.derived).flatten(),
    asks,
    wires: modules.map(m => m.wires).flatten(),
    processes,
    timers,
    settings,
    unfinished,
    audits: modules.map(m => m.audits).flatten(),
  }
  let program = { ..program, digest_keys: digest_keys(program), }
  { ..program, fingerprint: fingerprint(program), }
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
fn digest_keys(program : @plan.Program) -> Array[String] {
  let out : Array[String] = []
  let add = (name : String) => if !out.contains(name) { out.push(name) }
  for a in program.asks {
    a.digests.each(add)
  }
  program.expressions(x => {
    x.walk(part => if part is Apply(Digest(name), _) { add(name) })
  })
  out.sort_by((a, b) => a.compare(b))
  out
}
