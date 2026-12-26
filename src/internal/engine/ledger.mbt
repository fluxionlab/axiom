// Which rule has asked for what, and which has written it. Two rules of which nothing says who goes
// first must not meet in one place, or what comes of the dispatch would hang on an order that
// nobody has chosen.

///|
/// One step of the way that has led to a turn.
#derive(Eq)
priv enum Mark {
  /// A list of rules, which of them, and whether it is said to wait for those above.
  Nth(Int32, Int32, Bool)
  /// Which row of a set, and whether their order was chosen.
  Pass(Int32, Bool)
  /// Which of the things a turn has caused, and what it was. By this it is told apart from every
  /// other, whatever its name and state are.
  Caused(Int32, Cause)
}

///|
/// What can cause rules, for saying which is done first.
#derive(Eq)
priv enum Cause {
  Start
  Birth(String)
  Enters(String, String, String)
}

///|
/// One rule done for one row.
priv struct Turn {
  n : Int32
  step : @plan.StepPlan
  /// The list the rule stands in, and its place there: by these two rules are told apart.
  list : Int32
  nth : Int32
  event : Happened
  /// The turns without which this one would not be.
  causes : Array[Int32]
  path : Array[Mark]
  seen : Map[Place, Unit]
  /// Asked only for whether the row may be moved on from there.
  from_only : Map[Place, Unit]
  wrote : Map[Place, Wrote]
  /// Written, and still what it was.
  still : Map[Place, Unit]
  /// The key it goes by when it takes the row that is there or makes one, and what it would give it.
  mut born_by : (Place, @plan.Cells)?
  mut born : @plan.RowKey?
  mut asks_new : Bool
  /// Where it has made that row: the how manieth thing it has caused. Else -1.
  mut first : Int32
  /// What alone has kept the row out of the set.
  out : Array[(Place, @plan.Ast)]
  /// The rows that did not fit when the set was looked at for all of them.
  aside : Array[Aside]
  /// Written from the row itself, whatever has caused it.
  by_host : Map[Place, Unit]
  /// The row did not fit, and nothing was done with it.
  mut passed_over : @plan.RowKey?
}

///|
priv struct Aside {
  row : @plan.RowKey
  seen : Array[Place]
  out : Array[(Place, @plan.Ast)]
}

///|
priv enum Wrote {
  /// Something is added: whichever comes first, it comes to the same.
  Adds
  /// A value that is in the rule itself, or in the payload.
  Always(@plan.Value)
  Moved(@plan.Value)
  /// Worked out, and whether from what stood there.
  Worked(@plan.Value, Bool)
  Gone
}

///|
/// A row this dispatch has made.
priv struct Made {
  causes : Array[Int32]
  path : Array[Mark]
  at : Int32
  birth : @plan.Cells
}

///|
/// A total, and those who have written what it goes by of one row.
priv struct Crossing {
  at : Place
  turns : Array[Turn]
  mut real : Bool
  /// Of the last or the first of several: which turn, the cell it has written, and what alone keeps
  /// the row out.
  from : Array[(Int32, Place?, Array[(Place, @plan.Ast)])]
}

///|
/// A set that was gone through.
priv struct Sweep {
  turn : Turn
  entity : String
  within : String
  anchor : String
  where_ : @plan.Ast
  with_new : Bool?
  at : Int32
  had : Array[@plan.RowKey]
}

///|
priv struct Taken {
  row : @plan.Stored
  turn : Int32
  at : Int32
}

///|
/// What the decision, or what had to hold before it, has gone by.
priv struct Basis {
  at : Place
  value : @plan.Value
  /// Why the number from before is the one that counts.
  why : String?
  /// It was read as one of a set: the entity, the reference, and the anchor.
  batch : Children?
}

///|
priv struct BasisSet {
  set : Children
  except : (String, String)?
  where_ : @plan.Ast
  ids : Array[String]
  /// Why one more of them later on is right.
  why : String?
}

///|
priv struct Ledger {
  turns : Array[Turn]
  mut turn : Turn?
  mut nth : Int32
  mut clock : Int32
  /// Nothing is written down.
  mut mute : Int32
  /// A condition is being worked out: what it asks is kept here until it is known what it is for.
  mut glance : Array[Place]?
  /// The last time something that refuses has asked it, and what that was.
  asked : Map[Place, (Int32, String)]
  /// The same for each row of a set in turn, and by which reference.
  asked_all : Map[Place, (Int32, String)]
  /// The last time it became another value because of the old one, and by whom.
  changed : Map[Place, (Int32, String)]
  /// Every value it has had.
  values : Map[Place, Array[@plan.Value]]
  bases : Array[Basis]
  sets : Array[BasisSet]
  mut basing : Array[(Place, @plan.Value)]?
  crossings : Map[(Place, @plan.RowKey?), Crossing]
  sweeps : Array[Sweep]
  taken : Array[Taken]
  /// Since the last turn was over: what each total was, and how each row stood in a line.
  totals : Map[Place, @plan.Value]
  lines : Map[(Place, @plan.RowKey), (@plan.Value, @plan.Value)?]
  moved_by : Map[Place, String]
  entered_by : Map[(@plan.RowKey, String, String), String]
  /// Several rows of one kind came at once, and there are rules for each.
  mut brothers : Bool
  /// It is all done once more, the later ones of such rows not counted before it is their turn.
  second_look : Bool
  mut not_yet : Array[@plan.RowKey]
  mut sees_all : Bool
  missed : Map[String, Unit]
  /// The rules that say of their set that it may be gone through in any order.
  any_way : Map[String, Unit]
  /// It is all done once more, and these sets from the other end.
  other_way : Bool
  /// It is that of one call in a layer.
  layered : Bool
}

///|
fn Ledger::new(
  second_look~ : Bool = false,
  other_way~ : Bool = false,
) -> Ledger {
  {
    turns: [],
    turn: None,
    nth: 0,
    clock: 0,
    mute: 0,
    glance: None,
    asked: Map([]),
    asked_all: Map([]),
    changed: Map([]),
    values: Map([]),
    bases: [],
    sets: [],
    basing: None,
    crossings: Map([]),
    sweeps: [],
    taken: [],
    totals: Map([]),
    lines: Map([]),
    moved_by: Map([]),
    entered_by: Map([]),
    brothers: false,
    second_look,
    not_yet: [],
    sees_all: false,
    missed: Map([]),
    any_way: Map([]),
    other_way,
    layered: false,
  }
}

///|
fn Ledger::tick(self : Ledger) -> Int32 {
  self.clock += 1
  self.clock
}

///|
/// A total the decision has gone by has become another by the rows it hands over itself.
async fn Work::decided_rows_count(self : Work) -> Unit {
  for one in self.ledger.bases {
    if one.at is Cell(row, column) &&
      self.derived_at(one.at) is Some({ formula: Count | Sum(_), .. }) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) != Some(one.value) {
      self.ledger.changed[one.at] = (
        self.ledger.tick(),
        "the rows it hands over",
      )
    }
  }
}

///|
fn Turn::label(self : Turn) -> String {
  self.step.name
}

///|
fn Turn::same_rule(self : Turn, other : Turn) -> Bool {
  self.list == other.list && self.nth == other.nth
}

///|
fn Turn::says(self : Turn) -> String {
  match self.event.row {
    Some(row) => "\{row.entity} \{row.id}"
    None => "the start"
  }
}

///|
/// Somebody goes by what stands there.
fn Ledger::saw(self : Ledger, at : Place, value? : @plan.Value) -> Unit {
  guard self.mute == 0 else { return }
  if self.basing is Some(basing) && value is Some(value) {
    basing.push((at, value))
  }
  if self.glance is Some(glance) {
    if !glance.contains(at) {
      glance.push(at)
    }
    return
  }
  // What it has written itself is its own, whoever else there is.
  // In a layer that it has added to it itself does not keep others from adding too.
  if self.turn is Some(turn) &&
    (
      !turn.wrote.contains(at) ||
      (self.layered && turn.wrote.get(at) is Some(Adds))
    ) {
    turn.seen[at] = ()
    turn.from_only.remove(at)
  }
}

///|
/// What these were asked for is known now: `refuses` where nothing hangs on it but whether the
/// dispatch goes on.
fn Ledger::looked(
  self : Ledger,
  places : Array[Place],
  refuses : Bool,
  what : String,
) -> Unit {
  guard self.mute == 0 else { return }
  for at in places {
    if self.turn is Some(turn) && !turn.wrote.contains(at) {
      turn.seen[at] = ()
      turn.from_only.remove(at)
    }
    if refuses {
      self.asked[at] = (self.tick(), what)
      if self.turn is Some({ step: { host: Each(each), .. }, .. }) {
        self.asked_all[at] = (self.tick(), each.within)
      }
    }
  }
}

///|
/// `grows`: the new value was worked out from the old one, so that whoever has gone by that has gone
/// by something else.
fn Ledger::put(
  self : Ledger,
  at : Place,
  how : Wrote,
  grows~ : Bool = false,
) -> Unit {
  if self.turn is Some(turn) {
    turn.wrote[at] = match (turn.wrote.get(at), how) {
      (None, _) | (Some(Adds), Adds) => how
      (Some(_), Gone) => Gone
      (Some(_), Always(v) | Moved(v) | Worked(v, _)) => Worked(v, false)
      (Some(before), Adds) => before
    }
  }
  if grows {
    let by = match self.turn {
      Some(turn) => turn.label()
      None => "what it hands over"
    }
    self.changed[at] = (self.tick(), by)
  }
}

///|
/// A cell becomes something else.
fn Ledger::becomes(
  self : Ledger,
  at : Place,
  was : @plan.Value,
  now : @plan.Value,
  by : String,
) -> Unit {
  match self.values.get(at) {
    Some(values) => values.push(now)
    None => self.values[at] = [was, now]
  }
  self.moved_by[at] = by
}

///|
fn Ledger::begin(
  self : Ledger,
  step : @plan.StepPlan,
  list : Int32,
  nth : Int32,
  event : Happened,
  path : Array[Mark],
  causes : Array[Int32],
) -> Turn raise @run.Stop {
  guard self.turns.length() < 10_000 else {
    raise Broken("\{step.name}: one rule causes another without end")
  }
  let turn : Turn = {
    n: self.turns.length(),
    step,
    list,
    nth,
    event,
    causes,
    path,
    seen: Map([]),
    from_only: Map([]),
    wrote: Map([]),
    still: Map([]),
    born_by: None,
    born: None,
    asks_new: false,
    first: -1,
    out: [],
    aside: [],
    by_host: Map([]),
    passed_over: None,
  }
  self.turns.push(turn)
  self.turn = Some(turn)
  self.nth = 0
  turn
}

///|
/// The way to the next thing that happens.
fn Ledger::next(self : Ledger, cause : Cause) -> Array[Mark] {
  match self.turn {
    None => [Caused(self.nth, cause)]
    Some(turn) => [..turn.path, Caused(self.nth, cause)]
  }
}

///|
/// The turns without which what this one does would not be.
fn Ledger::causes(self : Ledger) -> Array[Int32] {
  match self.turn {
    None => []
    Some(turn) => [..turn.causes, turn.n]
  }
}

///|
/// Works out a condition, and gives what it has asked for as well.
async fn Work::weigh(self : Work, f : async () -> Bool) -> (Bool, Array[Place]) {
  let ledger = self.ledger
  let was = ledger.glance
  let places = []
  ledger.glance = Some(places)
  defer {
    ledger.glance = was
  }
  (f(), places)
}

///|
/// Without it being written down who asks. That it is held is made sure of all the same.
async fn[T] Work::unnoted(self : Work, f : async () -> T) -> T {
  self.ledger.mute += 1
  defer {
    self.ledger.mute -= 1
  }
  f()
}

///|
/// Without making sure that it is held.
async fn[T] Work::unwatched(self : Work, f : async () -> T) -> T {
  self.quiet += 1
  defer {
    self.quiet -= 1
  }
  f()
}

///|
/// Whether it cannot become anything else while the row is there. What is personal can be erased,
/// but by no rule: here it counts as what it is declared.
fn Work::steady(self : Work, at : Place) -> Bool {
  guard at is Cell(row, column) &&
    self.program().entity(row.entity) is Some(entity) &&
    entity.column(column) is Some(plan) else {
    return false
  }
  plan.how is (Fixed | Link | Caller(_)) ||
  (
    self.program().limits_of(row.entity) is Some(limits) &&
    limits.sequences.iter().any(s => s.0 == column)
  )
}

///|
fn Work::derived_at(self : Work, at : Place) -> @plan.DerivedPlan? {
  guard at is Cell(row, column) else { return None }
  self.run.engine.index.derived.get((row.entity, column))
}

///|
/// Whether a row fits a set, all that was asked for it, and what alone keeps it out. Where that is
/// something that never changes, the rest does not matter.
///
/// A row that does not fit need not be held: whoever would make it fit needs its anchor, and that
/// is. One that fits has to be.
async fn Work::fits(
  self : Work,
  where_ : @plan.Ast,
  eyes : Eyes,
) -> (Bool, Array[Place], Array[(Place, @plan.Ast)]) {
  let mut all = true
  let seen : Array[Place] = []
  let out : Array[(Place, @plan.Ast)] = []
  for part in parts(where_) {
    let (yes, places) = self.weigh(() => {
      self.unwatched(() => self.ask(() => @eval.holds(part, eyes)))
    })
    for at in places {
      if !seen.contains(at) {
        seen.push(at)
      }
    }
    if !yes {
      if places.iter().all(at => self.steady(at)) {
        return (false, [], [])
      }
      all = false
      if places is [one] {
        out.push((one, part))
      }
    }
  }
  if all {
    self.unnoted(() => {
      self.ask(() => {
        for at in seen {
          self.look(at)
        }
      })
    })
  }
  (all, seen, out)
}

///|
/// Whether either is said to be done first. Seen from where the two ways part. `alike`: they are two
/// turns of one rule.
fn Work::said(
  self : Work,
  a : Array[Mark],
  b : Array[Mark],
  alike : Bool,
) -> Bool {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    if a[i] == b[i] {
      continue
    }
    return match (a[i], b[i]) {
      (Nth(g, x, p), Nth(h, y, q)) => g == h && (if x < y { q } else { p })
      (Pass(_, p), Pass(_, _)) => p
      (Caused(x, s), Caused(y, t)) =>
        (alike && x != y) || self.after(s, t) || self.after(t, s)
      _ => false
    }
  }
  false
}

///|
/// Whether the rules of `one` are said to wait for those of `other`.
fn Work::after(self : Work, one : Cause, other : Cause) -> Bool {
  one != other &&
  self.program().wires
  .iter()
  .any(w => one.is_(w.on) && w.after.iter().any(s => other.is_(s)))
}

///|
fn Cause::is_(self : Cause, source : @plan.SourcePlan) -> Bool {
  match (source, self) {
    (Born(entity), Birth(e)) => e == entity
    (Enters(entity~, column~, state~), Enters(e, c, s)) =>
      e == entity && c == column && s == state
    _ => false
  }
}

///|
/// Whether one of the two is done first by what is written. Where two rules would both make the same
/// row and nothing says which of them does, what the row causes would come after the other one just
/// as well: only what is in order either way is.
fn Work::ordered(self : Work, a : Turn, b : Turn) -> Bool {
  guard self.in_order_as(a, b, a.causes, b.causes, a.path, b.path) else {
    return false
  }
  let turns = self.ledger.turns.filter(t => t.born_by is Some(_))
  for one in turns {
    guard one.first >= 0 && one.born_by is Some((key, _)) else { continue }
    for other in turns {
      guard other.n != one.n &&
        other.born_by is Some((k, _)) &&
        k == key &&
        !self.in_order_as(
          one,
          other,
          one.causes,
          other.causes,
          one.path,
          other.path,
        ) else {
        continue
      }
      let (ac, ap) = a.behind(one, other)
      let (bc, bp) = b.behind(one, other)
      if !self.in_order_as(a, b, ac, bc, ap, bp) {
        return false
      }
    }
  }
  true
}

///|
fn Work::in_order_as(
  self : Work,
  a : Turn,
  b : Turn,
  a_causes : Array[Int32],
  b_causes : Array[Int32],
  a_path : Array[Mark],
  b_path : Array[Mark],
) -> Bool {
  a.n == b.n ||
  a_causes.contains(b.n) ||
  b_causes.contains(a.n) ||
  self.said(a_path, b_path, a.same_rule(b))
}

///|
/// Its causes and its way, had `other` made the row that `one` has made.
fn Turn::behind(
  self : Turn,
  one : Turn,
  other : Turn,
) -> (Array[Int32], Array[Mark]) {
  let n = one.path.length()
  guard self.path.length() > n &&
    self.path[n] is Caused(at, _) &&
    at == one.first &&
    self.causes.contains(one.n) else {
    return (self.causes, self.path)
  }
  let since = self.causes.filter(c => c != one.n && !one.causes.contains(c))
  ([..other.causes, other.n, ..since], [..other.path, ..self.path[n:]])
}
