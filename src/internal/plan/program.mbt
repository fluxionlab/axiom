///|
/// A value an application is given when it is opened.
#derive(Eq, Debug)
pub(all) struct SettingPlan {
  name : String
  ty : TypePlan
}

///|
/// A whole application, checked. Everything that runs reads this and never the modules.
#derive(Debug)
pub(all) struct Program {
  entities : Array[EntityPlan]
  /// One for each entity, in the same order.
  limits : Array[LimitsPlan]
  derived : Array[DerivedPlan]
  asks : Array[AskPlan]
  wires : Array[WirePlan]
  /// Of the rules of which something is said besides what they do.
  said : Array[SaidPlan]
  processes : Array[ProcessPlan]
  timers : Array[TimerPlan]
  /// Those the queries go by, each once, and those that these go by in turn.
  policies : Array[PolicyPlan]
  queries : Array[QueryPlan]
  waits : Array[WaitPlan]
  settings : Array[SettingPlan]
  /// The names of the keys digests are made with.
  digest_keys : Array[String]
  contacts : Array[ContactPlan]
  unfinished : UnfinishedPlan?
  /// The entities of which it is not put on record what becomes of their rows.
  unrecorded : Array[String]
  /// What each kind of dispatch holds, and how strongly. Whoever runs one takes it from here and
  /// from `doors`, and works none of it out again.
  roots : Array[RootPlan]
  doors : Array[DoorPlan]
  /// Two versions of an application may run on one database only when this is the same.
  fingerprint : String
}

///|
/// Nothing declared. A test puts in what it needs: `{ ..Program::empty(), entities: [...] }`.
pub fn Program::empty() -> Program {
  {
    entities: [],
    limits: [],
    derived: [],
    asks: [],
    wires: [],
    said: [],
    processes: [],
    timers: [],
    policies: [],
    queries: [],
    waits: [],
    settings: [],
    digest_keys: [],
    contacts: [],
    unfinished: None,
    unrecorded: [],
    roots: [],
    doors: [],
    fingerprint: "",
  }
}

///|
pub fn Program::entity(self : Program, name : String) -> EntityPlan? {
  self.entities.iter().find_first(e => e.name == name)
}

///|
pub fn Program::limits_of(self : Program, entity : String) -> LimitsPlan? {
  self.limits.iter().find_first(l => l.entity == entity)
}

///|
pub fn Program::ask(self : Program, name : String) -> AskPlan? {
  self.asks.iter().find_first(a => a.name == name)
}

///|
pub fn Program::process(self : Program, name : String) -> ProcessPlan? {
  self.processes.iter().find_first(p => p.name == name)
}

///|
pub fn Program::timer(self : Program, name : String) -> TimerPlan? {
  self.timers.iter().find_first(t => t.name == name)
}

///|
pub fn Program::query(self : Program, name : String) -> QueryPlan? {
  self.queries.iter().find_first(q => q.name == name)
}

///|
pub fn Program::wait(self : Program, name : String) -> WaitPlan? {
  self.waits.iter().find_first(w => w.name == name)
}

///|
/// What a dispatch from here has to hold. There being none is an error of the kernel: such a
/// dispatch must not commit.
pub fn Program::root(self : Program, root : RootKey) -> RootPlan? {
  self.roots.iter().find_first(r => r.root == root)
}
