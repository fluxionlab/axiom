///|
/// What is certain of a row at some moment: columns with a state, and columns fixed at birth.
pub type Known = Map[String, @plan.Lit]

///|
/// A node of the tree, with what the checks and the locks have to know of it besides.
pub struct Happening {
  plan : @plan.NodePlan
  /// The row is like one of these when it happens. A column that is in none of them may be anything.
  ways : Array[Known]
  /// The row was born by the very effect that brought this about.
  newborn : Bool
  /// The place in `Tree::doings` of the rule that did it; -1 where no rule did.
  by : Int32
  /// It happens whenever the dispatch commits.
  priv mut sure : Bool
}

///|
/// A rule, as one node causes it.
pub struct Doing {
  node : Int32
  /// The place in `Program::caused_by` of that node.
  place : Int32
  listed : @plan.ListedPlan
  /// The row it is about is the row of the node.
  same_row : Bool
  /// What the row of the node may be like when the turn of this rule comes: what is done before it may
  /// have changed it.
  mut now : Array[Known]
  /// The places of the arms that can be done.
  arms : Array[Int32]
  /// What led to the node: each rule and which of its branches, the first one first. A row the decision
  /// hands over has a number below zero in the place of a rule.
  path : Array[(Int32, @plan.BranchPlan)]
  priv mut sure : Bool
}

///|
pub fn Doing::step(self : Doing) -> @plan.StepPlan {
  self.listed.step
}

///|
/// Everything that can come of one kind of dispatch. What can be done is told once, here; the checks,
/// the locks and the listing go by it.
///
/// Whether two things are the same, or two rows, is always told by the effect that brought them about,
/// never by the names of what stands on the way.
pub struct Tree {
  root : @plan.RootKey
  priv program : @plan.Program
  nodes : Array[Happening]
  doings : Array[Doing]
  /// The rules each node causes, by their places in `doings`.
  caused : Array[Array[Int32]]
  /// Who moves a state: the entity and the column, then which rule, in which arm, from where to where.
  priv moves : Map[
    (String, String),
    Array[(Int32, Int32, Array[String], String)],
  ]
  /// The ways on which a rule comes back to itself with nothing changed, each by the names of the rules.
  endless : Array[Array[String]]
  /// It was given up: more can come of it than anybody can look through.
  mut too_many : Bool
}

///|
/// So many rules may come of one dispatch, each counted as often as something causes it.
let most_doings : Int32 = 5000

///|
/// So many ways a row may be like are told apart. Beyond that a column counts as unknown.
let most_ways : Int32 = 256

///|
/// The tree of a dispatch that starts from here.
///
/// It only ever grows: what is done first may move a state that a rule further on asks, and then an arm
/// of that one can be done that could not be before. It is gone through again until there is nothing
/// more, so that an arm is left out only where it is certain that it cannot be done.
pub fn Tree::of(program : @plan.Program, root : @plan.RootKey) -> Tree {
  let tree = {
    root,
    program,
    nodes: [],
    doings: [],
    caused: [],
    moves: Map([]),
    endless: [],
    too_many: false,
  }
  let first = (entity : String, happens : @plan.HappensPlan) => {
    tree.happen({ entity, happens, from: None, }, [Map([])], false, -1)
  }
  match root {
    Asked(name) => first(name, Asked)
    Due(name) => first(program.timer(name).map_or(name, t => t.entity), Due)
    Completed(name)
    | Failed(name)
    | LateCompleted(name)
    | LateFailed(name)
    | TurnedCompleted(name)
    | TurnedFailed(name)
    | Unknown(name)
    | Nowhere(name) =>
      first(program.process(name).map_or(name, p => p.entity), Answered)
    Seed => ()
  }
  if root is Asked(name) && program.ask(name) is Some(ask) {
    for entity in ask.appends {
      if ask.decided(entity) is Some(from) {
        tree.birth(entity, from, None, -1)
      }
    }
  }
  // Where nothing is done nothing is recorded.
  if !(root is (Nowhere(_) | Seed)) {
    for entity in program.audits {
      if program.recorded(entity) is Some(from) {
        tree.birth(entity, from, None, -1)
      }
    }
  }
  for more = true; more; {
    let mut grew = false
    for i = 0; i < tree.doings.length(); i = i + 1 {
      if tree.look_again(i) {
        grew = true
      }
    }
    continue grew
  }
  tree.settle_sure()
  tree
}

///|
fn Tree::happen(
  self : Tree,
  plan : @plan.NodePlan,
  ways : Array[Known],
  newborn : Bool,
  by : Int32,
) -> Unit {
  let node = self.nodes.length()
  self.nodes.push({ plan, ways, newborn, by, sure: false, })
  self.caused.push([])
  let path = match plan.from {
    None => []
    Some(from) =>
      if by < 0 {
        [(-1 - from.effect, from.branch)]
      } else {
        [..self.doings[by].path, (by, from.branch)]
      }
  }
  for place, listed in self.program.listed(self.root, plan) {
    self.cause(node, place, listed, path)
  }
}

///|
fn Tree::cause(
  self : Tree,
  node : Int32,
  place : Int32,
  listed : @plan.ListedPlan,
  path : Array[(Int32, @plan.BranchPlan)],
) -> Unit {
  let step = listed.step
  if self.doings.length() >= most_doings {
    self.too_many = true
    return
  }
  let ways = self.nodes[node].ways
  let back = path
    .iter()
    .any(p => {
      p.0 >= 0 &&
      self.doings[p.0].step().name == step.name &&
      self.nodes[self.doings[p.0].node].plan.happens ==
      self.nodes[node].plan.happens &&
      self.nodes[self.doings[p.0].node].ways == ways
    })
  if back {
    let names = path
      .iter()
      .filter(p => p.0 >= 0)
      .map(p => self.doings[p.0].step().name)
      .collect()
    names.push(step.name)
    if !self.endless.contains(names) {
      self.endless.push(names)
    }
    return
  }
  let own = match step.host {
    At(OwnRow) | At(ById(IdOf(Event), missing=_)) => true
    _ => false
  }
  let i = self.doings.length()
  self.doings.push({
    node,
    place,
    listed,
    same_row: own && step.entity == self.nodes[node].plan.entity,
    now: [],
    arms: [],
    path,
    sure: false,
  })
  self.caused[node].push(i)
  for one in step.branches() {
    if !(one.0 is Arm(_)) {
      self.act(i, one.0, one.1)
    }
  }
  ignore(self.look_again(i))
}

///|
/// Tells anew which arms can be done, and goes on from those that are new. Whether there are any.
fn Tree::look_again(self : Tree, i : Int32) -> Bool {
  let doing = self.doings[i]
  doing.now = self.may_be(i)
  let mut grew = false
  for arm in self.can_be_done(i) {
    if !doing.arms.contains(arm) {
      doing.arms.push(arm)
      grew = true
      self.act(i, Arm(arm), doing.step().arms[arm].then)
    }
  }
  doing.arms.sort()
  grew
}

///|
/// What this branch does, each thing by the effect that does it.
fn Tree::act(
  self : Tree,
  i : Int32,
  branch : @plan.BranchPlan,
  then : @plan.ThenPlan,
) -> Unit {
  guard then is Apply(effects) else { return }
  let doing = self.doings[i]
  let step = doing.step()
  let from = (effect : Int32) => {
    step.from(node=doing.node, step=doing.place, branch~, effect~)
  }
  let entity = step.entity
  if then.change() is Some(first) {
    let columns : Array[String] = []
    let after : Known = Map([])
    for e in effects {
      let more = match e {
        Set(c) | SetIfGiven(c) => [c.column]
        Moves(column~, to~, ..) => {
          after[column] = Choice(to)
          [column]
        }
        Rewrite(all) => all
        Remove | Born(_, entity=_) => []
      }
      for c in more {
        if !columns.contains(c) {
          columns.push(c)
        }
      }
    }
    self.happen(
      { entity, happens: Changed(columns), from: Some(from(first)), },
      [after],
      false,
      i,
    )
  }
  for n, e in effects {
    match e {
      Moves(column~, from=starts, to~, or_refuse=_) => {
        if branch is Arm(arm) {
          let mover = (i, arm, starts, to)
          match self.moves.get((entity, column)) {
            Some(all) => all.push(mover)
            None => self.moves[(entity, column)] = [mover]
          }
        }
        self.happen(
          { entity, happens: Enters(column~, state=to), from: Some(from(n)), },
          [Map::from_array([(column, @plan.Lit::Choice(to))])],
          false,
          i,
        )
      }
      Born(entity~, cells) => self.birth(entity, from(n), Some(cells), i)
      Remove =>
        for gone in [entity, ..self.program.goes_along(entity)] {
          self.happen(
            { entity: gone, happens: Removed, from: Some(from(n)), },
            [Map([])],
            false,
            i,
          )
        }
      Set(_) | SetIfGiven(_) | Rewrite(_) => ()
    }
  }
}

///|
/// A new row, and the states it is born in. `cells`: what it is given, where a rule says it.
fn Tree::birth(
  self : Tree,
  entity : String,
  from : @plan.FromPlan,
  cells : Array[@plan.CellPlan]?,
  by : Int32,
) -> Unit {
  let columns = self.program.entity(entity).map_or([], e => e.columns)
  let given = (column : String) => {
    match cells {
      Some(cells) =>
        cells.iter().find_first(c => c.column == column).map(c => c.value)
      None => None
    }
  }
  let states : Array[(String, Array[String])] = []
  let mut ways : Array[Known] = [Map([])]
  for c in columns {
    let may : Array[@plan.Lit] = match (c.how, given(c.name)) {
      (State(_), Some(Lit(Choice(s)))) => [Choice(s)]
      (State(plan), _) => plan.born.map(s => @plan.Lit::Choice(s))
      // Only what cannot be erased stays as it was given.
      (Fixed, Some(Lit(Bool(_) | Choice(_) as v))) if !c.ty.personal() => [v]
      _ => continue
    }
    if c.how is State(_) {
      states.push(
        (
          c.name,
          may.filter_map(v => if v is Choice(s) { Some(s) } else { None }),
        ),
      )
    }
    guard ways.length() * may.length() <= most_ways else { continue }
    ways = ways
      .map(way => {
        may.map(v => {
          let out = way.copy()
          out[c.name] = v
          out
        })
      })
      .flatten()
  }
  self.happen({ entity, happens: Born, from: Some(from), }, ways, true, by)
  for one in states {
    let (column, all) = one
    for state in all {
      let in_it : Array[Known] = []
      for way in ways {
        match way.get(column) {
          Some(v) => if v == Choice(state) { in_it.push(way) }
          None => {
            let out = way.copy()
            out[column] = Choice(state)
            in_it.push(out)
          }
        }
      }
      self.happen(
        { entity, happens: Enters(column~, state~), from: Some(from), },
        in_it,
        true,
        by,
      )
    }
  }
}

///|
/// The parts that all have to hold.
pub fn conjuncts(ast : @plan.Ast) -> Array[@plan.Ast] {
  match ast {
    Apply(And, parts) => parts.map(conjuncts).flatten()
    x => [x]
  }
}

///|
/// What a condition comes to when these rows are like that.
pub fn settled(ast : @plan.Ast, known : Array[(@plan.Row, Known)]) -> Bool? {
  let of = (x : @plan.Ast) => {
    guard x is Cell(row, { hops: [], column, .. }) else { return None }
    known.iter().find_first(k => k.0 == row).bind(k => k.1.get(column))
  }
  match ast.settled(of) {
    Some(Bool(v)) => Some(v)
    _ => None
  }
}

///|
/// The arms that can be done when its turn comes.
fn Tree::can_be_done(self : Tree, i : Int32) -> Array[Int32] {
  let doing = self.doings[i]
  let was = self.nodes[doing.node].ways
  let out : Array[Int32] = []
  for now in doing.now {
    let known : Array[(@plan.Row, Known)] = [(Event, now)]
    if doing.same_row {
      known.push((Host, now))
    }
    if was is [was] {
      known.push((Was, was))
    }
    for n, arm in doing.step().arms {
      let holds = match arm.if_ {
        Always | Otherwise => Some(true)
        When(cond) => settled(cond, known)
        Judged(_, _, _, called=_) => None
      }
      if holds != Some(false) && !out.contains(n) {
        out.push(n)
      }
      if holds == Some(true) {
        break
      }
    }
  }
  out.sort()
  out
}

///|
/// Which row it is, as far as that can be told.
priv enum Origin {
  /// Born of this effect.
  BornOf(@plan.FromPlan)
  /// The one the answer or the timer names.
  OwnOne
  /// The one this rule is about.
  HostOf(Int32)
}

///|
fn Tree::event_row(self : Tree, i : Int32) -> Origin {
  let node = self.nodes[self.doings[i].node]
  match node.plan.from {
    None => OwnOne
    Some(from) =>
      if node.newborn {
        BornOf(from)
      } else {
        self.host_row(node.by)
      }
  }
}

///|
fn Tree::host_row(self : Tree, i : Int32) -> Origin {
  if self.doings[i].same_row {
    self.event_row(i)
  } else {
    HostOf(i)
  }
}

///|
/// It is certain that they are two rows.
fn Tree::apart(self : Tree, a : Origin, b : Origin) -> Bool {
  match (a, b) {
    (BornOf(a), BornOf(b)) => a != b
    (BornOf(_), OwnOne) | (OwnOne, BornOf(_)) => true
    (BornOf(_), HostOf(i)) | (HostOf(i), BornOf(_)) =>
      self.doings[i].step().host is Each({ with_new: Some(false), .. })
    _ => false
  }
}

///|
/// The rows these two rules are about are two for certain.
pub fn Tree::hosts_apart(self : Tree, a : Int32, b : Int32) -> Bool {
  self.apart(self.host_row(a), self.host_row(b))
}

///|
/// The row that has caused `b` is another one than the row `a` is about, for certain.
pub fn Tree::apart_from_event(self : Tree, a : Int32, b : Int32) -> Bool {
  self.apart(self.host_row(a), self.event_row(b))
}

///|
/// The same row has caused both: by the same effect, or by two of one branch that moved the row it is
/// about. Two rows that one branch has made are two rows, be they in the same state.
pub fn Tree::siblings(self : Tree, a : Int32, b : Int32) -> Bool {
  let (x, y) = (self.doings[a], self.doings[b])
  let (p, q) = (self.nodes[x.node], self.nodes[y.node])
  let moved = match (p.plan.from, q.plan.from) {
    (Some(f), Some(g)) => f == g || (!p.newborn && !q.newborn)
    _ => false
  }
  x.node == y.node ||
  (x.path == y.path && p.plan.entity == q.plan.entity && moved)
}

///|
/// `a` stands on the way to `b`.
pub fn Tree::before(self : Tree, a : Int32, b : Int32) -> Bool {
  self.doings[b].path.iter().any(p => p.0 == a)
}

///|
/// One branch or the other is done, and never both.
pub fn Tree::exclusive(self : Tree, a : Int32, b : Int32) -> Bool {
  let (p, q) = (self.doings[a].path, self.doings[b].path)
  for i = 0; i < p.length() && i < q.length(); i = i + 1 {
    if p[i].0 != q[i].0 {
      return false
    }
    if p[i].1 != q[i].1 {
      // A rule that had to make its row goes on with its own arms.
      return !(p[i].1 is Newborn || q[i].1 is Newborn)
    }
  }
  false
}

///|
/// Of two rules caused by the same thing, or by two things the same branch has done: `a` is done after
/// `b` for certain. Only an order that is written down counts.
pub fn Tree::later_than(self : Tree, a : Int32, b : Int32) -> Bool {
  let (x, y) = (self.doings[a], self.doings[b])
  if x.node == y.node {
    return x.listed.list == y.listed.list &&
      x.listed.nth > y.listed.nth &&
      x.step().after_above
  }
  let (p, q) = (self.nodes[x.node].plan, self.nodes[y.node].plan)
  self.program.wires
  .iter()
  .any(w => w.on.is_(p) && !w.on.is_(q) && w.after.iter().any(o => o.is_(q)))
}

///|
/// The rule is done for several rows, one after the other.
fn Tree::is_batch(self : Tree, i : Int32) -> Bool {
  i < 0 || self.doings[i].step().host is Each(_)
}

///|
/// Whether arm `arm` of `m` may be done before `n`, as far as that is told by what stands from the place
/// `from` on in the path of `n`. `mine`: what `m` changes is the very row that has caused `n`, so the
/// rounds of other rows do not count.
pub fn Tree::may_precede(
  self : Tree,
  m : Int32,
  arm : Int32,
  n : Int32,
  from : Int32,
  mine : Bool,
) -> Bool {
  let p = self.doings[n].path
  let q = self.doings[m].path
  // A rule that had to make its row goes on with its own arms.
  let alike = (x : @plan.BranchPlan, y : @plan.BranchPlan) => {
    x == y || x is Newborn || y is Newborn
  }
  let mut d = 0
  while d < p.length() &&
        d < q.length() &&
        p[d].0 == q[d].0 &&
        alike(p[d].1, q[d].1) {
    d += 1
  }
  let a = if d < q.length() { q[d].0 } else { m }
  // The round of a row before this one is over by then, with all that it has caused.
  let rounds = (upto : Int32) => {
    let mut yes = false
    for j in from..<upto {
      yes = yes || self.is_batch(p[j].0)
    }
    yes && !mine
  }
  if d < p.length() && a == p[d].0 {
    if d == q.length() && d == p.length() - 1 && p[d].1 is Newborn {
      return true
    }
    return d >= from &&
      ((d == q.length() && p[d].1 == Arm(arm)) || rounds(d + 1))
  }
  if d < from {
    return false
  }
  let b = if d < p.length() { p[d].0 } else { n }
  if a == b {
    return self.is_batch(n) || rounds(d)
  }
  a < 0 || b < 0 || rounds(d) || !self.later_than(a, b)
}

///|
/// `m` goes through a set and leaves out the row that has caused it, which is the one that has caused
/// `n`. Not where a set stands above them: the round of another row changes it all the same.
fn Tree::leaves_out(self : Tree, m : Int32, n : Int32) -> Bool {
  self.doings[m].step().host is Each(each) &&
  self.doings[m].node == self.doings[n].node &&
  !self.repeats(n) &&
  conjuncts(each.where_)
  .iter()
  .any(c => {
    c
    is (Apply(Not, [Apply(Equal, [IdOf(Line), IdOf(Event)])])
    | Apply(Not, [Apply(Equal, [IdOf(Event), IdOf(Line)])]))
  })
}

///|
/// What has caused it may have been done for several rows.
pub fn Tree::repeats(self : Tree, i : Int32) -> Bool {
  self.doings[i].path.iter().any(p => self.is_batch(p.0))
}

///|
/// The states the row that has caused `n` may be in when its turn comes, where it was in one of `from`.
pub fn Tree::drift(
  self : Tree,
  n : Int32,
  column : String,
  from : Array[String],
) -> Array[String] {
  let doing = self.doings[n]
  let entity = self.nodes[doing.node].plan.entity
  guard self.moves.get((entity, column)) is Some(all) else { return from }
  let row = self.event_row(n)
  // All rows a decision hands over are there before the first of them causes anything.
  let level = if doing.path is [(i, _)] && i < 0 {
    0
  } else {
    doing.path.length()
  }
  let near = all.filter(x => {
    let host = self.host_row(x.0)
    let mine = self.doings[x.0].same_row &&
      (
        (host is BornOf(_) && row is BornOf(_)) ||
        (host is OwnOne && row is OwnOne)
      )
    !self.apart(host, row) &&
    !self.leaves_out(x.0, n) &&
    self.may_precede(x.0, x.1, n, level, mine)
  })
  let out = from.copy()
  for more = true; more; {
    let mut grew = false
    for x in near {
      if !out.contains(x.3) && x.2.iter().any(s => out.contains(s)) {
        out.push(x.3)
        grew = true
      }
    }
    continue grew
  }
  out
}

///|
/// All that the row that has caused it may be like when its turn comes.
fn Tree::may_be(self : Tree, i : Int32) -> Array[Known] {
  let node = self.nodes[self.doings[i].node]
  let entity = self.program.entity(node.plan.entity)
  let all : Array[Known] = []
  for way in node.ways {
    let mut out : Array[Known] = [Map([])]
    for column, value in way {
      let may = if value is Choice(s) &&
        entity.bind(e => e.column(column)) is Some({ how: State(_), .. }) {
        self.drift(i, column, [s]).map(s => @plan.Lit::Choice(s))
      } else {
        [value]
      }
      guard out.length() * may.length() <= most_ways else { continue }
      out = out
        .map(x => {
          may.map(v => {
            let y = x.copy()
            y[column] = v
            y
          })
        })
        .flatten()
    }
    for x in out {
      if !all.contains(x) {
        all.push(x)
      }
    }
  }
  all
}

///|
/// Tells what happens whenever the dispatch commits. The parent of each node stands before it.
fn Tree::settle_sure(self : Tree) -> Unit {
  for i, node in self.nodes {
    node.sure = match node.plan.from {
      None => true
      Some({ branch: Decided, .. }) => node.ways.length() == 1
      Some({ branch: Arm(_), .. }) => {
        let doing = self.doings[node.by]
        doing.sure && self.only_way(node.by)
      }
      Some(_) => false
    }
    for d in self.caused[i] {
      self.doings[d].sure = node.sure
    }
  }
}

///|
/// Where it commits, there is one arm it can have done, and it has done it for one row.
fn Tree::only_way(self : Tree, i : Int32) -> Bool {
  let step = self.doings[i].step()
  let refuses = (t : @plan.ThenPlan?) => t is (None | Some(Refuse(_)))
  self.doings[i].arms
  .iter()
  .filter(a => !(step.arms[a].then is Refuse(_)))
  .count() <=
  1 &&
  (match step.host {
    At(OwnRow) | At(OrBorn(_, key=_, rest=_)) => true
    At(ById(_, missing~)) => refuses(missing)
    At(ByKey(_, key=_, missing~)) => refuses(Some(missing))
    At(ByMaybe(_, none~, missing~)) => refuses(Some(none)) && refuses(missing)
    Each(_) => false
  })
}

///|
pub fn Tree::is_sure(self : Tree, i : Int32) -> Bool {
  self.doings[i].sure
}
