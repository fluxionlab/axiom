// What the rules of a dispatch have gone by, and what they have written: for what was foreseen of
// them to be held against, and for telling whether what the decision went by is still so in the end.

///|
/// One rule done for one row.
priv struct Turn {
  n : Int32
  step : @plan.StepPlan
  /// The row it is about, or that it looked for by its id and did not find any more.
  mut about : @plan.RowKey?
  seen : Map[Place, Unit]
  /// Which rows there are, wherever it has gone by that: of this entity, with something in these columns.
  sought : Map[(String, Array[String]), Unit]
  /// The rows it has made.
  bore : Map[@plan.RowKey, Unit]
  wrote : Map[Place, Wrote]
  /// Written, and still what it was: who is on record for it where another has made it so in this layer.
  still : Map[Place, Array[@land.Origin]]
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
  /// In which layer, and by which of those done in it. None where no rule has made it: it was handed
  /// over by the decision, or is a record of the dispatch.
  layer : Int32
  call : Call?
  /// The turn that has made it, by its number.
  turn : Int32?
  at : Int32
  birth : @plan.Cells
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
  /// Which of the things the decision has handed over is being put there.
  mut nth : Int32
  mut clock : Int32
  /// Nothing is written down.
  mut mute : Int32
  /// A condition is being worked out: what it asks is kept here until it is known what it is for.
  mut glance : Array[Place]?
  /// The last time something that refuses has asked it, and what that was.
  asked : Map[Place, (Int32, String)]
  /// The same by a rule that goes through the rows of a set.
  asked_each : Map[Place, Int32]
  /// The last time it became another value because of the old one, and by whom.
  changed : Map[Place, (Int32, String)]
  /// Only in a test, see `asks_anew`: since when a cell the decision has gone by is another, but for what would be so
  /// whatever it was; and those of which that was asked and is not so.
  moved : Map[Place, Int32]
  grown : Map[Place, Unit]
  bases : Array[Basis]
  sets : Array[BasisSet]
  /// The decision hands over its rows. What is written without a rule at any other time is not its own.
  mut handing : Bool
  /// The rows that have come into a set of `sets`, by its number: since when, and by whom. None where the
  /// decision has put it there itself.
  joined : Map[(Int32, @plan.RowKey), (Int32, String?)]
  /// Since when a total counts a row, where it has not done so from the beginning. Only of rows that could
  /// be of a set in `sets`.
  counts : Map[(Place, @plan.RowKey), Int32]
  /// The last time a rule has written any row.
  mut wrote_at : Int32?
  mut basing : Array[(Place, @plan.Value)]?
  /// A value is being worked out: every cell that is read for it, as it is now or as it was.
  mut reading : Map[Place, Unit]?
  /// Since the last turn was over: what each total was, and how each row stood in a line.
  totals : Map[Place, @plan.Value]
  lines : Map[(Place, @plan.RowKey), (@plan.Value, @plan.Value)?]
  /// Of each row that was made or has gone because others did, the group it stands for, and its key.
  stands_for : Map[@plan.RowKey, (String, @plan.Cells)]
  round : Round
}

///|
/// In a test it is all done twice more, one turn after the other, each finding all that is done by then: once with
/// whatever is in no order the one way round, and once the other way. If two have to do with each other of which nobody
/// was asked which is first, one of these comes to something else than the first time.
#derive(Eq)
priv enum Round {
  First
  Forth
  Back
}

///|
fn Ledger::new(round~ : Round = First) -> Ledger {
  {
    turns: [],
    turn: None,
    nth: 0,
    clock: 0,
    mute: 0,
    glance: None,
    asked: Map([]),
    asked_each: Map([]),
    changed: Map([]),
    moved: Map([]),
    grown: Map([]),
    bases: [],
    sets: [],
    handing: false,
    joined: Map([]),
    counts: Map([]),
    wrote_at: None,
    basing: None,
    reading: None,
    totals: Map([]),
    lines: Map([]),
    stands_for: Map([]),
    round,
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
/// Who writes just now: the rule whose turn it is. None where the decision hands over its rows. Where neither is,
/// no rule is left, and somebody is erased or was before.
fn Ledger::by_whom(self : Ledger) -> String? {
  match self.turn {
    Some(turn) => Some(turn.step.name)
    None if self.handing => None
    None => Some("the erasing")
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
  // What it has written itself is its own. That it has added to it does not keep others from adding
  // too.
  if self.turn is Some(turn) &&
    (!turn.wrote.contains(at) || turn.wrote.get(at) is Some(Adds)) {
    turn.seen[at] = ()
  }
}

///|
/// Somebody goes by which rows there are with something in these columns.
fn Ledger::seeks(
  self : Ledger,
  entity : String,
  columns : Array[String],
) -> Unit {
  if self.mute == 0 && self.turn is Some(turn) {
    turn.sought[(entity, columns)] = ()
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
    }
    if refuses {
      self.asked[at] = (self.tick(), what)
      if self.turn is Some({ step: { host: Each(_), .. }, .. }) {
        self.asked_each[at] = self.tick()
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
    let by = self.by_whom().unwrap_or("what it hands over")
    self.changed[at] = (self.tick(), by)
  }
}

///|
fn Ledger::begin(self : Ledger, step : @plan.StepPlan) -> Turn {
  let turn : Turn = {
    n: self.turns.length(),
    step,
    about: None,
    seen: Map([]),
    sought: Map([]),
    bore: Map([]),
    wrote: Map([]),
    still: Map([]),
  }
  self.turns.push(turn)
  self.turn = Some(turn)
  turn
}

///|
/// Works out a condition, and gives what it has asked for as well.
async fn Work::weigh(self : Work, f : async () -> Bool) -> (Bool, Array[Place]) {
  let places = []
  (self.noting(places, f), places)
}

///|
/// Whatever is asked for goes in here, also where it comes to nothing, and to no turn.
async fn[T] Work::noting(
  self : Work,
  places : Array[Place],
  f : async () -> T,
) -> T {
  let ledger = self.ledger
  let was = ledger.glance
  ledger.glance = Some(places)
  defer {
    ledger.glance = was
  }
  f()
}

///|
/// Works out a value, and gives every cell that was read for it as well: on whichever way it was come to, and
/// whether as it is or as it was.
async fn[T] Work::worked_from(
  self : Work,
  f : async () -> T,
) -> (T, Map[Place, Unit]) {
  let ledger = self.ledger
  let was = ledger.reading
  let read = Map([])
  ledger.reading = Some(read)
  defer {
    ledger.reading = was
  }
  (f(), read)
}

///|
/// Whether what stood in this cell has a say in what was worked out from these: it is one of them, or one of them
/// is a total that goes by it.
async fn Work::has_a_say(
  self : Work,
  at : Place,
  read : Map[Place, Unit],
) -> Bool {
  if read.contains(at) {
    return true
  }
  guard read.keys().any(one => self.derived_at(one) is Some(_)) else {
    return false
  }
  let above = [at]
  for i = 0; i < above.length(); i = i + 1 {
    guard above[i] is Cell(row, column) &&
      self.ask(() => self.store.get(row)) is Some(now) else {
      continue
    }
    for d in self.facts().sources.get(row.entity).unwrap_or([]) {
      guard d.own_columns().contains(column) &&
        self.ask(() => self.store.group_in(d, now.cells)) is Some(of) else {
        continue
      }
      for id in self.ask(() => self.store.hosts_in(d, of)) {
        let total = Place::Cell({ entity: d.entity, id, }, d.column)
        if read.contains(total) {
          return true
        }
        if !above.contains(total) {
          above.push(total)
        }
      }
    }
  }
  false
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
/// Whether it cannot become anything else while the row is there.
fn Work::steady(self : Work, at : Place) -> Bool {
  at is Cell(row, column) && self.facts().steady(row.entity, column)
}

///|
fn Work::derived_at(self : Work, at : Place) -> @plan.DerivedPlan? {
  guard at is Cell(row, column) else { return None }
  self.run.engine.index.facts.derived.get((row.entity, column))
}

///|
/// Whether a row fits a set, and all that was asked for it. Where what keeps it out is something that
/// never changes, the rest does not matter.
///
/// A row that does not fit need not be held: whoever would change what stands in it needs its anchor, and that
/// is. One that fits has to be. Where it goes by other rows, those have to be held either way: whoever writes one
/// of them does not come by the anchor. Only where it is kept out by what stands in itself do they not matter.
async fn Work::fits(
  self : Work,
  where_ : @plan.Ast,
  row : @plan.RowKey,
  eyes : Eyes,
) -> (Bool, Array[Place]) {
  let mut all = true
  let mut by_itself = false
  let seen : Array[Place] = []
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
        return (false, [])
      }
      if places.iter().all(at => at.row() == Some(row) || self.steady(at)) {
        by_itself = true
      }
      all = false
    }
  }
  if !by_itself {
    self.unnoted(() => {
      self.ask(() => {
        for at in seen {
          if all || at.row() != Some(row) {
            self.look(at)
          }
        }
      })
    })
  }
  (all, seen)
}
