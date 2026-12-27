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
  /// What some pens have said of an order and decides nothing, by the rule and the pen.
  idle : Array[Idle]
  /// Of which rules it is said that they go by what was there before, where nobody changes it in their layer.
  as_read_idle : Array[(String, @plan.Kind)]
  /// The values that are put back over what others may have made of the cell. Where there is one, the application is not
  /// opened.
  put_back : Array[PutBack]
  /// What a dispatch goes by.
  table : @order.Table
}

///|
/// What a pen has said of when a rule has its turn, or in which order the rows of its set have theirs, and nothing goes by
/// it.
pub struct Idle {
  rule : String
  pen : String
  /// It is said of the rows of its set.
  rows : Bool
  /// They do meet others, in what this pen has no say in; else nothing that has to do with it has anything from this pen.
  no_say : Bool
}

///|
/// What has been said by the pens, by the rule, the pen, and whether it is of the rows of its set: whether it decides
/// anything, and whether there is anything there which it could.
priv struct Heard {
  of : Map[(String, String, Bool), (Bool, Bool)]
}

///|
fn Heard::add(
  self : Heard,
  rule : String,
  pen : String,
  rows : Bool,
  decides : Bool,
  meets : Bool,
) -> Unit {
  let (before, met) = self.of.get((rule, pen, rows)).unwrap_or((false, false))
  self.of[(rule, pen, rows)] = (before || decides, met || meets)
}

///|
fn Heard::idle(self : Heard) -> Array[Idle] {
  let out = []
  for by, found in self.of {
    let (rule, pen, rows) = by
    let (decides, no_say) = found
    if !decides {
      out.push(Idle::{ rule, pen, rows, no_say, })
    }
  }
  out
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
  let all = rules.values().map(told => told.touches).collect()
  program.asks.each(ask => all.push(program.handed(ask)))
  let owners = @order.Owners::new(program, all)
  let heard : Heard = { of: Map([]), }
  let kept : AsItWas = { of: Map([]), at: Map([]), }
  let seats : Map[@plan.RootKey, Array[@order.Seats]] = Map([])
  for tree in trees {
    let root = said(tree.root)
    if tree.too_many {
      too_many.push(root)
      continue
    }
    for way in tree.endless {
      round.push((root, way))
    }
    let one = One::new(program, tree, rules, never, owners, heard, kept)
    seats[tree.root] = one.look(meeting => tell(meeting, root))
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
    seats~,
    as_it_was=kept.of,
  )
  let as_read_idle = []
  for name, told in rules {
    for kind in told.touches.as_read {
      if !(kept.at.get(name) is Some(at) && at.contains(kind)) {
        as_read_idle.push((name, kind))
      }
    }
  }
  {
    asked,
    ties,
    round,
    too_many,
    idle: heard.idle(),
    as_read_idle,
    put_back: put_back(program, trees),
    table,
  }
}

///|
/// Which rules go by what was there before others have changed it.
priv struct AsItWas {
  of : Map[String, Map[String, Unit]]
  /// In what.
  at : Map[String, Array[@plan.Kind]]
}

///|
fn AsItWas::add(
  self : AsItWas,
  rule : String,
  by : String,
  at : Array[@plan.Kind],
) -> Unit {
  guard at is [_, ..] else { return }
  self.of.get_or_init(rule, () => Map([]))[by] = ()
  self.at.get_or_init(rule, () => []).append(at)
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
  owners : @order.Owners
  heard : Heard
  kept : AsItWas
}

///|
fn One::new(
  program : @plan.Program,
  tree : @locks.Tree,
  rules : Map[String, @order.Told],
  never : @order.Never,
  owners : @order.Owners,
  heard : Heard,
  kept : AsItWas,
) -> One {
  let ask = if tree.root is Asked(name) { program.ask(name) } else { None }
  {
    program,
    tree,
    rules,
    never,
    owners,
    heard,
    kept,
    ones: ask.map_or([], a => a.ones),
    handed: ask.map(a => program.handed(a)),
  }
}

///|
/// A rule where it stands in a layer: once for each thing that causes it there.
priv struct Placed {
  step : @plan.StepPlan
  touches : @plan.Touches
  moves : Map[(String, String), Unit]
  own_row : Bool
  doings : Array[Int32]
}

///|
/// Gives back who is said to come first in each layer.
fn One::look(self : One, tell : (Meeting) -> Unit) -> Array[@order.Seats] {
  let layers : Array[Map[String, Placed]] = []
  for i, doing in self.tree.doings {
    let step = doing.step()
    let layer = doing.path.length()
    while layers.length() <= layer {
      layers.push(Map([]))
    }
    let { touches, moves, own_row, } = self.rules[step.name]
    layers[layer].get_or_init(step.name, () => {
      step,
      touches,
      moves,
      own_row,
      doings: [],
    }).doings.push(i)
  }
  layers.mapi((nth, layer) => {
    let rules = layer.values().collect()
    for a in rules {
      for b in rules {
        if self.may_ever_both(a, b) {
          self.kept.add(a.step.name, b.step.name, self.as_it_was(a, b))
        }
      }
      if a.step.host is Each(_) {
        self.kept.add(a.step.name, a.step.name, a.touches.rows_as_they_were())
      }
    }
    let (seats, wrong) = self.hear(rules)
    wrong.each(against => tell(Meeting::against(against)))
    for x, a in rules {
      if nth == 0 {
        self.look_at_handed(a, tell)
      }
      self.look_at_itself(a, tell)
      for b in rules[x + 1:] {
        self.look_at_two(a, b, tell)
      }
    }
    seats
  })
}

///|
/// What is said of when the rules of one layer have their turns, and where that puts them.
fn One::hear(
  self : One,
  layer : Array[Placed],
) -> (@order.Seats, Array[@order.Against]) {
  for a in layer {
    for turn in a.step.turns {
      self.heard.add(a.step.name, turn.pen, false, false, false)
    }
    if a.step.host is Each({ order_from: Some(pens), .. }) {
      let at = a.touches.rows_meet()
      for pen in pens {
        let decides = at.iter().any(kind => self.owners.has_a_say(pen, kind))
        self.heard.add(a.step.name, pen, true, decides, !(at is []))
      }
    }
  }
  let rules = layer.filter(a => a.step.turns is [_, ..])
  let as_it_was = (i : Int32, j : Int32) => {
    let (a, b) = (rules[i], rules[j])
    self.as_it_was(a, b) is [_, ..] && self.may_ever_both(a, b)
  }
  @order.Seats::of(rules.map(a => a.step), as_it_was~, (i, j) => {
    let (a, b) = (rules[i], rules[j])
    let meet = self.meet(a, b)
    // Whoever goes by what was there before need not say when it has its turn. Where a pen says it all the same, that is held
    // against it.
    let old = [..self.as_it_was(a, b), ..self.as_it_was(b, a)]
    // Which of two refusals is told is all that hangs on who is first.
    let at = if meet is [] &&
      old is [] &&
      @order.may_refuse(a.step) &&
      @order.may_refuse(b.step) {
      a.touches.both_ask(b.touches)
    } else {
      [..meet, ..old]
    }
    guard at is [_, ..] && self.may_ever_both(a, b) else { return None }
    let said = self.says_of(a, b, at)
    guard !(meet is [] && said.count is []) else { return None }
    for name in [a.step.name, b.step.name] {
      for pen in said.pens {
        self.heard.add(name, pen, false, said.count.contains(pen), true)
      }
    }
    Some(said)
  })
}

///|
/// Where the two have to do with each other, or one rule for two causes.
fn One::meet(_ : One, a : Placed, b : Placed) -> Array[@plan.Kind] {
  if a.step.name == b.step.name {
    a.touches.meets_itself(own_row=a.own_row)
  } else {
    a.touches.meets(b.touches)
  }
}

///|
/// Where the first goes by what was there before the second has changed it, as it is said of it.
fn One::as_it_was(_ : One, a : Placed, b : Placed) -> Array[@plan.Kind] {
  if a.step.name == b.step.name {
    a.touches.itself_as_it_was(own_row=a.own_row)
  } else {
    a.touches.as_it_was(b.touches)
  }
}

///|
/// Who has said which of the two is first there.
fn One::says_of(
  self : One,
  a : Placed,
  b : Placed,
  at : Array[@plan.Kind],
) -> @order.Between {
  self.owners.says_of(a.step, b.step, at, kind => {
    a.step.name == b.step.name ||
    a.touches.clash(b.touches, kind) ||
    (
      kind is Cell(entity, column) &&
      a.moves.contains((entity, column)) &&
      b.moves.contains((entity, column))
    )
  })
}

///|
/// The same with whose pens have a say there, and which of those that have given a turn have none.
fn One::told(self : One, one : Meeting, pens : Array[String]) -> Meeting {
  let whose = []
  for kind in one.at {
    let all = self.owners.whose(kind)
    if !whose.contains(all) {
      whose.push(all)
    }
  }
  let idle = pens.filter(pen => {
    !one.at.iter().any(kind => self.owners.has_a_say(pen, kind))
  })
  { ..one, whose, idle, }
}

///|
/// A decision and the rules it is asked with are one layer, and there is no saying which of them is first.
fn One::look_at_handed(
  self : One,
  a : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  guard self.handed is Some(handed) else { return }
  self.kept.add(
    a.step.name,
    @order.WHAT_IS_HANDED_OVER,
    a.touches.as_it_was(handed),
  )
  let at = handed.meets(a.touches)
  guard at is [_, ..] else { return }
  let old = a.touches.reading(at)
  let as_read = if handed.meets(old) is [] {
    [(a.step.name, old.as_it_was(handed))]
  } else {
    []
  }
  tell({ ..Meeting::new(a.step, a.step, at, Handed), as_read, })
}

///|
/// One rule that has several turns: for the rows of its set, and for several causes.
fn One::look_at_itself(
  self : One,
  a : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  // Of a set of which one row is taken there is no second for the same cause.
  if a.step.host is Each(each) && each.take != Some(1) {
    if each.order is By(_) && a.touches.rows_as_they_were() is [_, ..] {
      tell(Meeting::against(AsItWas(a.step.name)))
    }
    let at = a.touches.rows_meet()
    // The pens that have given them an order may have no say in all of it. One that no pen has given is the rule's own, for
    // the first few to be told by.
    let pens = each.order_from.unwrap_or([])
    let left = if !(each.order is By(_)) {
      at
    } else if each.order_from is None {
      []
    } else {
      at.filter(kind => {
        !pens.iter().any(pen => self.owners.has_a_say(pen, kind))
      })
    }
    if left is [_, ..] {
      let one = self.told(Meeting::new(a.step, a.step, left, Rows), pens)
      let old = a.touches.reading(left)
      let as_read = if old.rows_meet() is [] && !old.takes {
        [(a.step.name, old.rows_as_they_were())]
      } else {
        []
      }
      tell({ ..one, as_read, })
    }
  }
  let at = self.meet(a, a)
  guard at is [_, ..] else { return }
  let said = self.says_of(a, a, at)
  let unsaid = said.count is [] || !(said.left_out is [])
  guard self.may_ever_both(a, a) else {
    if unsaid {
      self.never.both.push((a.step.name, a.step.name))
    }
    return
  }
  if unsaid {
    tell(self.unsaid(a, a, said))
  } else if said.turns(a.step, a.step) is Some((line, _)) &&
    !self.is_told_by(line, a) {
    tell(Meeting::new(a.step, a.step, at, Tie))
  }
}

///|
/// It is not said which of the two is first, or not of all in which they meet.
fn One::unsaid(
  self : One,
  a : Placed,
  b : Placed,
  said : @order.Between,
) -> Meeting {
  let at = if said.count is [] { said.kinds } else { said.left_out }
  let one = self.told(Meeting::new(a.step, b.step, at, Meet), said.pens)
  { ..one, as_read: self.may_be_as_read(a, b), }
}

///|
/// Of which of the two it may be said that it goes by what was there before, so that nobody has to say who is first. None
/// where both write one column, or one takes away what the other writes.
fn One::may_be_as_read(
  self : One,
  a : Placed,
  b : Placed,
) -> Array[(String, Array[@plan.Kind])] {
  let at = self.meet(a, b)
  let old = (one : Placed) => { ..one, touches: one.touches.reading(at), }
  let (x, y) = (old(a), old(b))
  guard self.meet(x, y) is [] else { return [] }
  let out = [(a.step.name, self.as_it_was(x, y))]
  if a.step.name != b.step.name {
    out.push((b.step.name, self.as_it_was(y, x)))
  }
  out.filter(one => one.1 is [_, ..])
}

///|
fn One::look_at_two(
  self : One,
  a : Placed,
  b : Placed,
  tell : (Meeting) -> Unit,
) -> Unit {
  let at = self.meet(a, b)
  guard at is [_, ..] else { return }
  let said = self.says_of(a, b, at)
  let turns = if said.left_out is [] {
    said.turns(a.step, b.step)
  } else {
    None
  }
  if turns is Some((x, y)) && x.place != y.place {
    return
  }
  let two = (a.step.name, b.step.name)
  let level = turns.bind(both => @order.level(both.0, both.1))
  guard self.may_ever_both(a, b) else {
    if turns is None || level is Some(_) {
      self.never.both.push(two)
    }
    return
  }
  guard turns is Some((x, _)) else {
    tell(self.unsaid(a, b, said))
    return
  }
  if level is Some(level) {
    tell(Meeting::new(a.step, b.step, at, Level(level)))
    return
  }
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
/// Whether both ever have their turns in one dispatch.
fn One::may_ever_both(self : One, a : Placed, b : Placed) -> Bool {
  self.any_two(a, b, (i, j) => self.may_both(i, j))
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
    match one.of {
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
