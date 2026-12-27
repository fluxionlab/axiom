// What is foretold to be written into a row, and how much of it a rule has to reckon with. Many that have their
// turns in one layer may write into one row, and each of them asks of it: so nobody goes through what all of them write.

///|
/// The columns of a row that are foretold to be written, and by whom.
priv struct Turnings {
  of : Map[String, Array[Writes]]
}

///|
/// What one rule writes into one column in one layer.
priv struct Writes {
  step : @plan.StepPlan
  layer : Int32
  /// Each value once.
  all : Array[Turned]
  /// Which of them may be this, by `Value::mark`.
  of_value : Map[Int32, Array[Int32]]
  /// That for which it cannot be told yet what it comes to.
  mut untold : Turned?
}

///|
priv struct Turned {
  /// None where it cannot be told yet.
  value : @plan.Value?
  /// The row that caused it. None where several have.
  mut cause : At?
}

///|
fn Turnings::new() -> Turnings {
  { of: Map([]), }
}

///|
priv enum Heard {
  /// Nobody has written this there so far.
  First
  /// For another cause as well, and that was not known.
  More
  Known
}

///|
fn Turnings::write(
  self : Turnings,
  column : String,
  value : @plan.Value?,
  step : @plan.StepPlan,
  layer : Int32,
  cause : At?,
) -> Heard {
  let all = self.of.get_or_init(column, () => [])
  let writes = match
    all.iter().find_first(w => w.layer == layer && w.step.name == step.name) {
    Some(writes) => writes
    None => {
      let writes = { step, layer, all: [], of_value: Map([]), untold: None, }
      all.push(writes)
      writes
    }
  }
  match writes.of(value) {
    Some(t) =>
      if t.cause is Some(before) &&
        !(cause is Some(cause) && cause.same_row(before)) {
        t.cause = None
        More
      } else {
        Known
      }
    None => {
      let t = { value, cause, }
      match value {
        None => writes.untold = Some(t)
        Some(value) =>
          writes.of_value
          .get_or_init(value.mark(), () => [])
          .push(writes.all.length())
      }
      writes.all.push(t)
      First
    }
  }
}

///|
/// That which comes to this value, or that of which it cannot be told.
fn Writes::of(self : Writes, value : @plan.Value?) -> Turned? {
  guard value is Some(v) else { return self.untold }
  guard self.of_value.get(v.mark()) is Some(at) else { return None }
  for i in at {
    if self.all[i].value == value {
      return Some(self.all[i])
    }
  }
  None
}

///|
/// Of all that is foretold to be written into a row, what is done before the turn of one that asks.
priv struct Turning {
  /// None where nothing is foretold.
  all : Turnings?
  /// Whether what this rule writes in this layer is done before.
  before : (@plan.StepPlan, Int32) -> Before
  /// What the row is taken to have. Then a column counts only where it may come to be something else.
  has : @plan.Cells?
}

///|
priv enum Before {
  No
  Yes
  /// But not what it writes for this cause: that is the very turn that asks.
  But(At)
}

///|
let nothing_turns : Turning = { all: None, before: (_, _) => No, has: None, }

///|
/// Whether any of these that is done before is one that `fits`.
fn Writes::any(self : Writes, before : Before, fits : (Turned) -> Bool) -> Bool {
  match before {
    No => false
    Yes => self.all.iter().any(fits)
    But(cause) =>
      self.all
      .iter()
      .any(t => fits(t) && !(t.cause is Some(by) && by.same_row(cause)))
  }
}

///|
/// Whether the column is foretold to be written.
fn Turning::contains(self : Turning, column : String) -> Bool {
  guard self.all is Some(all) && all.of.get(column) is Some(all) else {
    return false
  }
  let has = match self.has {
    None => None
    Some(cells) => Some(cells.get(column))
  }
  all
  .iter()
  .any(w => {
    w.any((self.before)(w.step, w.layer), t => {
      match has {
        None => true
        Some(has) => t.value is None || t.value != has
      }
    })
  })
}

///|
fn Turning::is_empty(self : Turning) -> Bool {
  guard self.all is Some(all) else { return true }
  !all.of.keys().any(column => self.contains(column))
}

///|
/// Whether the column may come to be this.
fn Turning::may_be(
  self : Turning,
  column : String,
  value : @plan.Value,
) -> Bool {
  guard self.contains(column) &&
    self.all is Some(all) &&
    all.of.get(column) is Some(all) else {
    return false
  }
  all
  .iter()
  .any(w => {
    let before = (self.before)(w.step, w.layer)
    let is_one = (t : Turned?) => {
      guard t is Some(t) else { return false }
      match before {
        No => false
        Yes => true
        But(cause) => !(t.cause is Some(by) && by.same_row(cause))
      }
    }
    is_one(w.untold) || is_one(w.of(Some(value)))
  })
}
