///|
/// Everything that can start a dispatch, with the tree of what it can cause and what it holds for
/// that. `program.roots` and `program.doors` are what this gives; it reads neither.
pub fn roots(program : @plan.Program) -> Array[@plan.RootPlan] {
  let trees = trees(program)
  let sets = sets(program)
  // Whoever points at a row holds it only where somebody may take it away. The strongest lock is never
  // taken because of what others hold, so the first time through tells of which entities.
  let all = trees.map(t => Lines::of(program, t, sets, None))
  let strong : Array[String] = []
  for root in all {
    for line in root.rows {
      if line.strength is Strong && !strong.contains(line.entity) {
        strong.push(line.entity)
      }
    }
  }
  trees.map(t => Lines::of(program, t, sets, Some(strong)))
}

///|
/// The tree of every dispatch there can be.
pub fn trees(program : @plan.Program) -> Array[Tree] {
  let out : Array[Tree] = []
  let add = (root : @plan.RootKey) => out.push(Tree::of(program, root))
  for a in program.asks {
    add(Asked(a.name))
  }
  for p in program.processes {
    add(Completed(p.name))
    add(Failed(p.name))
    if p.late is Rules(completed~, failed~) {
      if completed is [_, ..] {
        add(LateCompleted(p.name))
      }
      if failed is [_, ..] {
        add(LateFailed(p.name))
      }
    }
    add(TurnedCompleted(p.name))
    add(TurnedFailed(p.name))
    add(Unknown(p.name))
    add(Nowhere(p.name))
  }
  for t in program.timers {
    add(Due(t.name))
  }
  out
}

///|
/// Which doors stand where, seen over all the roots: a door is for two who may come at once.
///
/// On PostgreSQL a shared lock joins those that are there already, so whoever waits for a stronger one
/// could be kept waiting for ever. There is one door for each pair that excludes each other: `KeyShare`
/// and `Change` do not, and pass none together.
pub fn doors(roots : Array[@plan.RootPlan]) -> Array[@plan.DoorPlan] {
  let taken : Map[String, Array[@plan.Strength]] = Map([])
  for root in roots {
    for line in root.rows {
      let all = taken.get_or_init(line.entity, () => [])
      if !all.contains(line.strength) {
        all.push(line.strength)
      }
    }
  }
  let out : Array[@plan.DoorPlan] = []
  for entity, all in taken {
    let has = (s : @plan.Strength) => all.contains(s)
    let key = has(KeyShare) && has(Strong)
    let share = has(Share) && (has(Change) || has(Strong))
    if key || share {
      out.push({ entity, key, share, })
    }
  }
  out.sort_by((a, b) => @plan.by_letters(a.entity, b.entity))
  out
}

///|
/// The table of 3.3 as one function: how strongly for this reason. `changes`: a column that is asked
/// can change. `strong`: a column that is written decides whether somebody counts as a caller.
///
/// Whoever goes by which rows there are holds their anchor, and whoever brings one in holds it too: the
/// two have to exclude each other. `Sweep`, `ReadAnchor` and `Numbered` change it, so a share is enough
/// for `SweepEnter` and `ReadEnter`; those who only ask that there is none share it, for many ask at
/// once, so `NoneEnter` changes it.
pub fn strength(
  why : @plan.Why,
  changes~ : Bool,
  strong~ : Bool,
) -> @plan.Strength {
  let asked : @plan.Strength = if changes { Share } else { KeyShare }
  let written : @plan.Strength = if strong { Strong } else { Change }
  match why {
    Caller
    | Mine
    | MineUp
    | GoesWith
    | GoesWithOther
    | WhoKnows
    | FoundByKey
    | Again => asked
    Present | PointedAt | Owner | GivesUpKey => KeyShare
    CallerUp
    | NoneAnchor
    | Seen
    | Needs
    | NeedsUp
    | HostAsked
    | Up
    | SweepEnter
    | ReadOf
    | ReadEnter
    | GateBirth
    | GateMove
    | LimitUp
    | DueUp
    | SentUp => Share
    // A read of one row takes it as if it were to be changed: stronger than it has to be, never wrong.
    Read
    | ReadAnchor
    | NoneEnter
    | Sweep
    | Numbered
    | Answered
    | AnsweredLate
    | Due
    | Waits
    | Received => Change
    Host | Total | TotalUp | RemovedParent | ErasedOf => written
    Erased | Removed | RemovedToo => Strong
  }
}
