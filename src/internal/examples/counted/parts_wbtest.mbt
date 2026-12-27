// Whether what these examples count is all there is: every part of the plan that is about many rows is found in one of
// their modules, or it is said here why nothing is sent for each row by it. A part that is new in the plan is an error
// below until it has a name, and with a name it is red until there is an example with it.

///|
/// All of one type of the plan, each led to by the one before it.
fn[A] each_there_is(first : A, after : (A) -> A?) -> Array[A] {
  let out = [first]
  while after(out[out.length() - 1]) is Some(next) {
    out.push(next)
  }
  out
}

///|
let nobodys : @plan.RefusalPlan = { code: "", status: 409, }

///|
/// How far what an expression goes by is from the row it is asked of.
fn how_far(ast : @plan.Ast) -> String {
  let mut far = 0
  let mut set = false
  let mut live = false
  ast
  .in_full()
  .walk(x => {
    match x {
      Cell(_, path) => far = far.max(path.hops.length())
      HowMany(_) => set = true
      IsLive(_, _) => live = true
      _ => ()
    }
  })
  if set {
    "how many there are"
  } else if live {
    "whether somebody counts"
  } else if far == 0 {
    "the row itself"
  } else if far == 1 {
    "one row away"
  } else {
    "two rows away"
  }
}

///|
let fars_there_are : Array[String] = [
  "the row itself", "one row away", "two rows away", "whether somebody counts",
]

///|
fn happens_text(happens : @plan.HappensPlan) -> String {
  match happens {
    Asked => "a request"
    Answered => "an answer"
    Due => "a moment has come"
    Born => "a row was made"
    Enters(..) => "a row came to a state"
    Changed(_) => "a column was changed"
    Removed => "a row was removed"
  }
}

///|
let happens_there_are : Array[String] = each_there_is(
  @plan.HappensPlan::Asked,
  x => {
    match x {
      Asked => Some(Answered)
      Answered => Some(Due)
      Due => Some(Born)
      Born => Some(Enters(column="", state=""))
      Enters(..) => Some(Changed([]))
      Changed(_) => Some(Removed)
      Removed => None
    }
  },
).map(happens_text)

///|
fn find_text(find : @plan.FindPlan) -> String {
  match find {
    ById(_, missing=_) => "by its id"
    ByMaybe(_, none=_, missing=_) => "by an id there may be"
    ByKey(_, ..) => "by a key"
    OrBorn(_, ..) => "by a key, or made"
    OwnRow => "the row itself"
  }
}

///|
let finds_there_are : Array[String] = {
  let none : @plan.ThenPlan = Skip(None)
  let id : @plan.Ast = MineId
  each_there_is(@plan.FindPlan::ById(id, missing=None), x => {
    match x {
      ById(_, missing=_) => Some(ByMaybe(id, none~, missing=None))
      ByMaybe(_, none=_, missing=_) => Some(ByKey(key=0, [], missing=none))
      ByKey(_, ..) => Some(OrBorn(key=0, [], rest=[]))
      OrBorn(_, ..) => Some(OwnRow)
      OwnRow => None
    }
  }).map(find_text)
}

///|
fn guard_text(guard_ : @plan.GuardPlan) -> String {
  match guard_ {
    Always => "always"
    When(_) => "when"
    Judged(_, _, _, called=_) => "judged by the application"
    Otherwise => "otherwise"
  }
}

///|
let guards_there_are : Array[String] = {
  let yes : @plan.Ast = MineId
  each_there_is(@plan.GuardPlan::Always, x => {
    match x {
      Always => Some(When(yes))
      When(_) => Some(Judged(Decide(""), yes, yes, called=""))
      Judged(_, _, _, called=_) => Some(Otherwise)
      Otherwise => None
    }
  }).map(guard_text)
}

///|
fn effect_text(effect : @plan.EffectPlan) -> String {
  match effect {
    Set(_) => "a column is set"
    SetIfGiven(_) => "a column is set where it is given"
    Moves(..) => "it moves to a state"
    Remove => "it is removed"
    Born(entity=_, _) => "one is made"
    Rewrite(_) => "it is written anew by the decision"
  }
}

///|
let effects_there_are : Array[String] = {
  let cell : @plan.CellPlan = {
    column: "",
    value: MineId,
    even_if: [],
    over: None,
  }
  each_there_is(@plan.EffectPlan::Set(cell), x => {
    match x {
      Set(_) => Some(SetIfGiven(cell))
      SetIfGiven(_) =>
        Some(Moves(column="", from=[], to="", or_refuse=Some(nobodys)))
      Moves(..) => Some(Remove)
      Remove => Some(Born(entity="", []))
      Born(entity=_, _) => Some(Rewrite([]))
      Rewrite(_) => None
    }
  }).map(effect_text)
}

///|
fn formula_text(formula : @plan.FormulaPlan) -> String {
  match formula {
    Count => "count"
    Sum(_) => "sum"
    Latest(..) => "latest"
    Earliest(..) => "earliest"
    Lookup(_) => "lookup"
  }
}

///|
let formulas_there_are : Array[String] = {
  let x : @plan.Ast = MineId
  each_there_is(@plan.FormulaPlan::Count, f => {
    match f {
      Count => Some(Sum(x))
      Sum(_) => Some(Latest(value=x, by=x))
      Latest(..) => Some(Earliest(value=x, by=x))
      Earliest(..) => Some(Lookup({ from: "", hops: [], column: "", ty: Int, }))
      Lookup(_) => None
    }
  }).map(formula_text)
}

///|
fn read_text(read : @plan.GuardedPlan) -> String {
  match read {
    One(key=None, ..) => "one by its id"
    One(key=Some(_), ..) => "one by a key"
    All(..) => "all that point at one"
    Peek(..) => "without holding"
  }
}

///|
let reads_there_are : Array[String] = each_there_is(
  @plan.GuardedPlan::One(entity="", key=None, columns=[], as_read=[]),
  x => {
    match x {
      One(key=None, ..) =>
        Some(One(entity="", key=Some(0), columns=[], as_read=[]))
      One(key=Some(_), ..) =>
        Some(
          All(
            entity="",
            within="",
            where_=None,
            may_leave_out=[],
            order=[],
            columns=[],
            as_read=[],
            may_grow=None,
          ),
        )
      All(..) => Some(Peek(entity="", columns=[], why=""))
      Peek(..) => None
    }
  },
).map(read_text)

///|
/// By what a rule goes through a set, beside its condition.
fn set_parts(each : @plan.EachPlan) -> Array[String] {
  // Named one by one: what is new here has to be told below as well.
  let {
    within: _,
    anchor: _,
    of: _,
    missing: _,
    if_none,
    where_,
    order,
    order_from: _,
    take,
    with_new,
    shut,
  } = each
  let out = ["set: \{how_far(where_)}"]
  out.push(
    match order {
      By(_) => "set: in an order"
      AnyOrder(_) => "set: in any order"
      Unsaid => "set: no order is said"
    },
  )
  if if_none is Some(_) {
    out.push("set: at least one")
  }
  if take is Some(_) {
    out.push("set: the first few")
  }
  if with_new is Some(true) {
    out.push("set: with the new ones")
  }
  if shut is Closed(cond, _) {
    out.push("door: \{how_far(cond)}")
  }
  out
}

///|
/// What is asked of a row as it is kept.
fn limit_parts(limits : @plan.LimitsPlan) -> Array[String] {
  let { entity: _, keys, gates, checks, aparts, one_of, on_remove, sequences, } = limits
  let out = []
  for key in keys {
    let {
      columns: _,
      while_,
      or_refuse: _,
      replays,
      gives_back,
      pair,
      itself: _,
    } = key
    out.push("limit: a key")
    if while_ is Some(_) {
      out.push("limit: a key that holds in some states")
    }
    if replays {
      out.push("limit: a key that replays")
    }
    if !gives_back.is_empty() {
      out.push("limit: a key that gives back")
    }
    if pair {
      out.push("limit: a key of a pair")
    }
  }
  for gate in gates {
    out.push("gate: \{how_far(gate.cond)}")
  }
  for check in checks {
    out.push("check: \{how_far(check.cond)}")
  }
  if !aparts.is_empty() {
    out.push("limit: no two at one time")
  }
  if !one_of.is_empty() {
    out.push("limit: one of several references")
  }
  if !sequences.is_empty() {
    out.push("limit: rows are numbered")
  }
  out
}

///|
fn parts_of(program : @plan.Program) -> Array[String] {
  let out = []
  let rule = (step : @plan.StepPlan) => {
    match step.host {
      At(find) => out.push("row: \{find_text(find)}")
      Each(each) => {
        out.push("row: each of a set")
        out.append(set_parts(each))
      }
    }
    for arm in step.arms {
      out.push("arm: \{guard_text(arm.if_)}")
      if arm.if_ is When(cond) {
        out.push("arm, when: \{how_far(cond)}")
      }
      match arm.then {
        Apply(effects) =>
          for effect in effects {
            out.push("done: \{effect_text(effect)}")
            if effect is Remove {
              for at in program.pointing_at(step.entity) {
                out.push(
                  "what points at one removed: \{if at.too { "it goes too" } else { "it is refused" }}",
                )
              }
            }
          }
        Refuse(_) | Skip(_) => ()
      }
    }
  }
  for root in program.roots {
    for node in root.nodes {
      let steps = program.caused_by(root.root, node)
      if !steps.is_empty() {
        out.push("cause: \{happens_text(node.happens)}")
      }
    }
  }
  program.steps(rule)
  for limits in program.limits {
    out.append(limit_parts(limits))
  }
  for d in program.derived {
    out.push("total: \{formula_text(d.formula)}")
  }
  for ask in program.asks {
    for read in ask.reads {
      out.push("decision: reads \{read_text(read)}")
      if read is All(where_=Some(cond), ..) {
        out.push("decision, all that point at one: \{how_far(cond)}")
      }
    }
    if !ask.rewrites.is_empty() {
      out.push("decision: writes rows there are")
    }
    if !ask.appends.is_empty() {
      out.push("decision: makes rows")
    }
    if !ask.needs.is_empty() {
      out.push("request: needs something to hold")
    }
  }
  if !program.processes.is_empty() {
    out.push("something is asked for outside")
  }
  if !program.timers.is_empty() {
    out.push("something has its moment")
  }
  for entity in program.entities {
    for column in entity.columns {
      if !column.owners.is_empty() {
        out.push(
          "somebody's: \{column.owners.map(o => o.path.hops.length()).fold(init=0, (a, b) => a.max(b))} rows away",
        )
      }
    }
  }
  out
}

///|
let parts_there_are : Array[String] = [
  ..happens_there_are.map(x => "cause: \{x}"),
  "row: each of a set",
  ..finds_there_are.map(x => "row: \{x}"),
  ..[
    "set", "door", "gate", "check", "arm, when", "decision, all that point at one",
  ]
  .map(at => fars_there_are.map(x => "\{at}: \{x}"))
  .flatten(),
  "set: in an order",
  "set: in any order",
  "set: no order is said",
  "set: at least one",
  "set: the first few",
  "set: with the new ones",
  ..guards_there_are.map(x => "arm: \{x}"),
  ..effects_there_are.map(x => "done: \{x}"),
  "limit: a key",
  "limit: a key that holds in some states",
  "limit: a key that replays",
  "limit: a key that gives back",
  "limit: a key of a pair",
  "limit: no two at one time",
  "limit: one of several references",
  "limit: rows are numbered",
  "what points at one removed: it is refused",
  "what points at one removed: it goes too",
  ..formulas_there_are.map(x => "total: \{x}"),
  ..reads_there_are.map(x => "decision: reads \{x}"),
  "decision: writes rows there are",
  "decision: makes rows",
  "request: needs something to hold",
  "something is asked for outside",
  "something has its moment",
  "somebody's: 0 rows away",
  "somebody's: 1 rows away",
  "somebody's: 2 rows away",
]

///|
/// Those no example here has, and why nothing is sent for each row by them.
let not_counted : Map[String, String] = Map([
  (
    "done: it is written anew by the decision", "it is said in another way now, by a row the decision hands over: nothing is to say it any more",
  ),
  ("decision: writes rows there are", "the same"),
  (
    "cause: a column was changed", "a rule hangs on a row that is made or comes to a state: `SourcePlan` has no other",
  ),
  ("cause: a row was removed", "the same"),
  (
    "check: whether somebody counts", "a check goes by what never changes, and that somebody counts may: it is refused",
  ),
  (
    "decision: reads one by a key", "one call asks for one row: how many it sends is what the decision has written",
  ),
  ("decision: reads without holding", "no application can say it"),
  (
    "request: needs something to hold", "each is written in the request: there are as many as there are written",
  ),
])

///|
/// Every so many-th of them.
fn[A] some(all : Array[A], each : Int32) -> Array[A] {
  Array::makei(all.length() / each, i => all[i * each])
}

///|
test "whatever there is in a plan that is about many rows is in one of these examples" {
  let cap = @kernel.Cap::mint()
  let had : Map[String, Unit] = Map([])
  let modules = [
    counted,
    many_ways,
    nested,
    owned,
    streets,
    growing,
    signs,
    purses,
    doors,
    memos_of_the_erased,
    ..some(all_peals(), 389).map(p => p.module_(p.knells())),
    ..all_odd.map(o => o.module_().0),
    ..some(all_switches(), 97).map(s => s.module_().0),
  ]
  for module_ in modules {
    for part in parts_of(@check.program([module_.plan(cap)])) {
      had[part] = ()
    }
  }
  let missing = parts_there_are.filter(part => {
    !had.contains(part) && !not_counted.contains(part)
  })
  let unknown = had
    .keys()
    .filter(part => !parts_there_are.contains(part))
    .collect()
  let needless = not_counted.keys().filter(part => had.contains(part)).collect()
  assert_eq((missing, unknown, needless), ([], [], []))
}
