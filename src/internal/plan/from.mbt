// Which one effect of which rule brought something about, and how the rules, their branches and
// their effects are counted. Whoever builds the tree of a dispatch and whoever runs the dispatch
// both count by what stands here, and neither counts by itself.

///|
/// A branch of a rule, or what else brings rows about without being a rule.
#derive(Eq, Hash, Debug)
pub(all) enum BranchPlan {
  /// The place in `StepPlan::arms`.
  Arm(Int32)
  /// `missing~`: the row it is about is not there.
  Missing
  /// `none~`: there is no id to go by.
  Nobody
  /// `OrBorn` has found no row. Its one effect is the birth, and the arms are gone through after it.
  Newborn
  /// The decision. The effect is the place in `AskPlan::appends`.
  Decided
  /// The record of every dispatch. The effect is the place in `Program::audits`.
  Recorded
}

///|
/// The one effect that brought a node about.
#derive(Eq, Hash, Debug)
pub(all) struct FromPlan {
  /// The node that caused it. It stands before this one.
  node : Int32
  /// For errors and the listing: the name of the rule, or of the interaction or the entity where no
  /// rule did it.
  rule : String
  /// The place of the rule in `Program::caused_by` of that node; 0 where no rule did it.
  step : Int32
  branch : BranchPlan
  /// The place in the `Apply` of the branch.
  ///
  /// All effects that write into the row of the rule make one change together: a `Changed` has the
  /// number `ThenPlan::change` gives. An `Enters` of that row has the number of its own `Moves`. A
  /// new row and the states it is born in have the number of the `Born`. Rows that go along with a
  /// removed one have the number of that `Remove` and its node, one node for each entity, however far
  /// down and by whichever column.
  effect : Int32
}

///|
pub fn StepPlan::from(
  self : StepPlan,
  node~ : Int32,
  step~ : Int32,
  branch~ : BranchPlan,
  effect~ : Int32,
) -> FromPlan {
  { node, rule: self.name, step, branch, effect, }
}

///|
/// Of a row of this entity that the decision hands over; none where it does not say it appends any.
pub fn AskPlan::decided(self : AskPlan, entity : String) -> FromPlan? {
  self.appends
  .search(entity)
  .map(effect => { node: 0, rule: self.name, step: 0, branch: Decided, effect, })
}

///|
/// Of a record that goes into this entity; none where there is no such record.
pub fn Program::recorded(self : Program, entity : String) -> FromPlan? {
  self.audits
  .search(entity)
  .map(effect => { node: 0, rule: entity, step: 0, branch: Recorded, effect, })
}

///|
/// Every branch there is, with what is done in it.
pub fn StepPlan::branches(self : StepPlan) -> Array[(BranchPlan, ThenPlan)] {
  let out : Array[(BranchPlan, ThenPlan)] = []
  match self.host {
    At(ByKey(key=_, _, missing~)) => out.push((Missing, missing))
    // Where it is not said, the row is there for certain, and there is no such branch.
    At(ById(_, missing~)) =>
      if missing is Some(then) {
        out.push((Missing, then))
      }
    At(ByMaybe(_, none~, missing~)) => {
      out.push((Nobody, none))
      if missing is Some(then) {
        out.push((Missing, then))
      }
    }
    At(OrBorn(key=_, cells, rest~)) =>
      out.push((Newborn, Apply([Born(entity=self.entity, [..cells, ..rest])])))
    At(OwnRow) | Each(_) => ()
  }
  for i, arm in self.arms {
    out.push((Arm(i), arm.then))
  }
  out
}

///|
/// The number of the change it makes to the row of the rule: the place of the first effect that
/// writes a column of it. None where there is no such effect.
pub fn ThenPlan::change(self : ThenPlan) -> Int32? {
  guard self is Apply(effects) else { return None }
  effects.search_by(e => e is (Set(_) | SetIfGiven(_) | Moves(..) | Rewrite(_)))
}

///|
/// A rule in the list it was written in: which list, and the place there. The rules a dispatch begins
/// with are the list -1, the others go by the place in `Program::wires`.
#derive(Debug)
pub(all) struct ListedPlan {
  list : Int32
  nth : Int32
  step : StepPlan
}

///|
/// The rules a node causes, in the order in which `FromPlan::step` counts them. That says nothing of
/// which is done first.
pub fn Program::caused_by(
  self : Program,
  root : RootKey,
  node : NodePlan,
) -> Array[StepPlan] {
  self.listed(root, node).map(l => l.step)
}

///|
/// The same, each with where it was written.
pub fn Program::listed(
  self : Program,
  root : RootKey,
  node : NodePlan,
) -> Array[ListedPlan] {
  guard node.from is Some(from) else {
    return self.first_steps(root).mapi((nth, step) => { list: -1, nth, step, })
  }
  // Nothing hangs on a record.
  if from.branch is Recorded {
    return []
  }
  let out = []
  for list, wire in self.wires {
    if wire.on.is_(node) {
      for nth, step in wire.steps {
        out.push({ list, nth, step, })
      }
    }
  }
  out
}

///|
/// Whether it is this that has happened.
pub fn SourcePlan::is_(self : SourcePlan, node : NodePlan) -> Bool {
  match (self, node.happens) {
    (Born(entity), Born) => entity == node.entity
    (Enters(entity~, column~, state~), Enters(column=c, state=s)) =>
      entity == node.entity && column == c && state == s
    _ => false
  }
}

///|
fn Program::first_steps(self : Program, root : RootKey) -> Array[StepPlan] {
  let of = (name : String, steps : (ProcessPlan) -> Array[StepPlan]) => {
    self.process(name).map(steps).unwrap_or([])
  }
  match root {
    Asked(name) => self.ask(name).map(a => a.steps).unwrap_or([])
    Due(name) => self.timer(name).map(t => t.steps).unwrap_or([])
    Completed(name) => of(name, p => p.completed)
    Failed(name) => of(name, p => p.failed)
    LateCompleted(name) =>
      of(name, p => if p.late is Rules(completed~, ..) { completed } else { [] })
    LateFailed(name) =>
      of(name, p => if p.late is Rules(failed~, ..) { failed } else { [] })
    TurnedCompleted(name) =>
      of(name, p => {
        if p.turned is Rules(completed~, ..) {
          completed
        } else {
          []
        }
      })
    TurnedFailed(name) =>
      of(name, p => if p.turned is Rules(failed~, ..) { failed } else { [] })
    Unknown(name) => of(name, p => [p.lost()])
    Nowhere(_) | Seed => []
  }
}

///|
/// The rule nobody writes: when all attempts are used up, the row goes to `unknown`.
pub fn ProcessPlan::lost(self : ProcessPlan) -> StepPlan {
  {
    name: "\{self.name} unknown",
    entity: self.entity,
    host: At(OwnRow),
    arms: [
      {
        if_: Always,
        then: Apply([
          Moves(
            column=self.column,
            from=self.starts,
            to=self.unknown,
            or_refuse=Some({ code: "not_waiting", status: 409, }),
          ),
        ]),
      },
    ],
    after_above: false,
    counts_all: None,
    line: None,
  }
}

///|
/// The tree does not say, or does not say clearly, where something belongs: an error of the kernel,
/// and `Broken` for whoever runs the dispatch.
#derive(Debug)
pub(all) suberror Astray {
  Astray(String)
}

///|
/// The one node of this entity that this effect brings about in this way. Of a `Changed` the columns
/// are not compared. None there, and more than one there, are both `Astray`: what is locked for a
/// node taken by mistake is not what has to be locked.
pub fn RootPlan::child(
  self : RootPlan,
  from : FromPlan,
  entity : String,
  happens : HappensPlan,
) -> Int32 raise Astray {
  let found = []
  for i, node in self.nodes {
    if node.from == Some(from) &&
      node.entity == entity &&
      node.happens.like(happens) {
      found.push(i)
    }
  }
  match found {
    [one] => one
    [] =>
      raise Astray(
        "\{from.rule}: the plan of what is held does not have what it does to \{entity}",
      )
    _ =>
      raise Astray(
        "\{from.rule}: the plan of what is held has what it does to \{entity} more than once",
      )
  }
}

///|
fn HappensPlan::like(self : HappensPlan, other : HappensPlan) -> Bool {
  match (self, other) {
    (Changed(_), Changed(_)) => true
    _ => self == other
  }
}
