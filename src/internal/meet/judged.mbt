// What the check comes to for a whole application, before it is opened.

///|
pub struct Judged {
  /// Of which two it has to be said which is first. Where there is one, the application is not opened.
  asked : Array[Meeting]
  /// Which two may be alike in all that the order goes by, so that ids tell it.
  ties : Array[Meeting]
  /// The ways on which a rule comes back to itself: what causes it, and the rules by their names, the first one also the
  /// last. Whether it ever goes round is told by what is stored.
  round : Array[(String, Array[String])]
  /// Of these more comes than can be looked through, so that nothing is known of them.
  too_many : Array[String]
  /// What a dispatch goes by.
  table : @order.Table
}

///|
/// Goes through all rules, and each two of one layer. Nothing is opened for it and nothing dispatched.
pub fn judged(program : @plan.Program) -> Judged {
  let round = []
  let too_many = []
  // The same rules may come of several roots, and one rule may stand at several places of one tree: whoever reads it
  // needs to be told once.
  let told : Map[(String, Int32), Meeting] = Map([])
  let tell = (one : Meeting, root : String) => {
    match told.get((one.who(), one.why.kind())) {
      Some(before) =>
        if !before.roots.contains(root) {
          before.roots.push(root)
        }
      None => {
        one.roots.push(root)
        told[(one.who(), one.why.kind())] = one
      }
    }
  }
  let rules : Map[String, @order.Told] = Map([])
  for all in [program.caused(), program.unwritten()] {
    for caused in all {
      let touches = program.touches(caused.step, caused.event)
      rules[caused.step.name] = {
        touches,
        moves: program.moved_by(touches),
        own_row: false,
      }
    }
  }
  let trees = @locks.trees(program)
  let own : Map[String, Bool] = Map([])
  for tree in trees {
    for doing in tree.doings {
      let name = doing.step().name
      own[name] = doing.same_row && own.get(name) != Some(false)
    }
  }
  for name, own in own {
    guard rules.get(name) is Some(told) else {
      abort("nothing is told of \{name}")
    }
    rules[name] = { ..told, own_row: own, }
  }
  let never : @order.Never = { both: [], for_one: [], }
  for tree in trees {
    let root = said(tree.root)
    if tree.too_many {
      too_many.push(root)
      continue
    }
    for way in tree.endless {
      round.push((root, way))
    }
    let one = One::new(program, tree, rules, never)
    one.look(meeting => tell(meeting, root))
  }
  let ties = []
  let asked = []
  for one in told.values() {
    if one.is_only_listed() {
      ties.push(one)
    } else {
      asked.push(one)
    }
  }
  let table = @order.Table::new(
    rules,
    asked=asked.map(one => one.two()),
    never~,
  )
  { asked, ties, round, too_many, table, }
}

///|
/// All that can come of one kind of dispatch.
priv struct One {
  program : @plan.Program
  tree : @locks.Tree
  rules : Map[String, @order.Told]
  /// Of which entities the decision hands over one row at most.
  ones : Array[String]
  handed : @plan.Touches?
  never : @order.Never
}

///|
fn One::new(
  program : @plan.Program,
  tree : @locks.Tree,
  rules : Map[String, @order.Told],
  never : @order.Never,
) -> One {
  let ask = if tree.root is Asked(name) { program.ask(name) } else { None }
  {
    program,
    tree,
    rules,
    never,
    ones: ask.map_or([], a => a.ones),
    handed: ask.map(a => program.handed(a)),
  }
}

///|
/// A rule where it stands in a layer: once for each thing that causes it there.
priv struct Placed {
  step : @plan.StepPlan
  touches : @plan.Touches
  own_row : Bool
  doings : Array[Int32]
}

///|
fn One::look(self : One, tell : (Meeting) -> Unit) -> Unit {
  let layers : Array[Map[String, Placed]] = []
  for i, doing in self.tree.doings {
    let step = doing.step()
    let layer = doing.path.length()
    while layers.length() <= layer {
      layers.push(Map([]))
    }
    let { touches, own_row, .. } = self.rules[step.name]
    layers[layer].get_or_init(step.name, () => {
      step,
      touches,
      own_row,
      doings: [],
    }).doings.push(i)
  }
  for nth, layer in layers {
    let rules = layer.values().collect()
    for x, a in rules {
      if nth == 0 {
        self.look_at_handed(a, tell)
      }
      self.look_at_itself(a, tell)
      for b in rules[x + 1:] {
        self.look_at_two(a, b, tell)
      }
    }
  }
}

///|
/// A decision and the rules it is asked with are one layer, and there is no saying which of them is first.
fn One::look_at_handed(
  self : One,
  a : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  guard self.handed is Some(handed) else { return }
  let at = handed.meets(a.touches)
  if at is [_, ..] {
    tell(Meeting::new(a.step, a.step, at, Handed))
  }
}

///|
/// One rule that has several turns: for the rows of its set, and for several causes.
fn One::look_at_itself(
  self : One,
  a : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  if a.step.host is Each(each) && !(each.order is By(_)) {
    let at = a.touches.rows_meet()
    if at is [_, ..] {
      tell(Meeting::new(a.step, a.step, at, Rows))
    }
  }
  let at = a.touches.meets_itself(own_row=a.own_row)
  guard at is [_, ..] else { return }
  guard self.any_two(a, a, (i, j) => self.may_both(i, j)) else {
    if a.step.line is None {
      self.never.both.push((a.step.name, a.step.name))
    }
    return
  }
  match a.step.line {
    None => tell(Meeting::new(a.step, a.step, at, Meet))
    Some(line) =>
      if !self.is_told_by(line, a) {
        tell(Meeting::new(a.step, a.step, at, Tie))
      }
  }
}

///|
fn One::look_at_two(
  self : One,
  a : Placed,
  b : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  let lines = (a.step.line, b.step.line)
  if lines is (Some(x), Some(y)) && x.place != y.place {
    return
  }
  let at = a.touches.meets(b.touches)
  guard at is [_, ..] else { return }
  let two = (a.step.name, b.step.name)
  let both = self.any_two(a, b, (i, j) => self.may_both(i, j))
  let level = match lines {
    (Some(x), Some(y)) => @order.level(x, y)
    _ => None
  }
  guard lines is (Some(x), Some(_)) && level is None else {
    if both {
      tell(
        Meeting::new(
          a.step,
          b.step,
          at,
          match level {
            Some(level) => Level(level)
            None => Meet
          },
        ),
      )
    } else {
      self.never.both.push(two)
    }
    return
  }
  guard both else { return }
  if self.any_two(a, b, (i, j) => {
      self.may_both(i, j) && self.tree.may_be_one_cause(i, j)
    }) {
    tell(Meeting::new(a.step, b.step, at, Level(OneCause)))
    return
  }
  self.never.for_one.push(two)
  if !self.is_told_by(x, a) {
    tell(Meeting::new(a.step, b.step, at, Tie))
  }
}

///|
fn One::any_two(
  _ : One,
  a : Placed,
  b : Placed,
  holds : (Int32, Int32) -> Bool,
) -> Bool {
  a.doings.iter().any(i => b.doings.iter().any(j => holds(i, j)))
}

///|
/// Whether both may be done in one dispatch; of one and the same, whether it may be done for two causes. One rule goes one
/// of its ways for one row, and so what comes of two of them never comes together, unless it is done for several rows.
fn One::may_both(self : One, i : Int32, j : Int32) -> Bool {
  let p = self.tree.doings[i].path
  let q = self.tree.doings[j].path
  for l in 0..<p.length() {
    let (by, branch) = p[l]
    let (other, its) = q[l]
    if by != other {
      return true
    }
    let several = if by < 0 {
      // The rows a decision hands over.
      !self.ones.contains(self.handed_as(i))
    } else {
      // No rule is caused by a row being removed, so the rows that go along with one do not count.
      self.tree.doings[by].step().host is Each(each) && each.take != Some(1)
    }
    if several {
      return true
    }
    if branch != its {
      return branch is Newborn || its is Newborn
    }
  }
  i != j
}

///|
/// Of which entity the row is that the decision has handed over, on the way to this rule.
fn One::handed_as(self : One, i : Int32) -> String {
  let mut at = self.tree.doings[i].node
  while self.tree.nodes[at].by >= 0 {
    at = self.tree.doings[self.tree.nodes[at].by].node
  }
  self.tree.nodes[at].plan.entity
}

///|
/// Whether what the order goes by is another for every two rows: a number that all rows are given one after the other, or
/// all that a key has.
fn One::is_told_by(self : One, line : @plan.LinePlan, a : Placed) -> Bool {
  guard a.doings is [first, ..] else { return false }
  let entity = self.tree.nodes[self.tree.doings[first].node].plan.entity
  guard self.program.limits_of(entity) is Some(limits) else { return false }
  let by = line.by.filter_map(one => {
    match one.0 {
      Cell(Event, { hops: [], column, .. }) => Some(column)
      _ => None
    }
  })
  limits.sequences
  .iter()
  .any(s => by.contains(s.0) && s.1.iter().all(c => by.contains(c))) ||
  limits.keys
  .iter()
  .any(key => {
    key.while_ is None &&
    !key.pair &&
    key.columns.iter().all(c => by.contains(c))
  })
}

///|
/// What a dispatch begins with, in words.
fn said(root : @plan.RootKey) -> String {
  match root {
    Asked(name) => "\{name} is asked"
    Completed(name) => "\{name} is completed"
    Failed(name) => "\{name} has failed"
    LateCompleted(name) => "\{name} is completed late"
    LateFailed(name) => "\{name} has failed, told late"
    TurnedCompleted(name) => "\{name} is completed after all"
    TurnedFailed(name) => "\{name} has failed after all"
    Unknown(name) => "nothing is known of \{name}"
    Nowhere(name) => "an answer to \{name} that no rule takes"
    Due(name) => "\{name} is due"
    Seed => "rows that a test puts there"
  }
}
