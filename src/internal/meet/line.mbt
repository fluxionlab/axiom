// Who is first of two rules, as far as that is seen from how they are written. A dispatch tells it of the values.

///|
/// Below nought where the first is first, nought where they stand in one place, None where it is not said. It always
/// holds for the two as they are: the one is done, all of it, and then the other.
fn placed(a : @plan.LinePlan?, b : @plan.LinePlan?) -> Int32? {
  guard a is Some(a) && b is Some(b) else { return None }
  Some(a.place.compare(b.place))
}

///|
/// Whether the first may have its turn before the second, and the second goes by that: it stands before it, or
/// they are in one place and it hangs on what has caused them.
fn may_be_before(a : @plan.LinePlan?, b : @plan.LinePlan?) -> Bool {
  placed(a, b) is Some(c) && c <= 0
}

///|
/// In which order they are gone through: those of which nothing is said come before all others.
fn place_of(line : @plan.LinePlan?) -> Int32 {
  match line {
    Some(l) => l.place
    None => -1
  }
}

///|
/// Why nothing tells two rules of one place apart. All of it is seen from how they are written.
pub(all) enum Level {
  /// The one goes by more than the other.
  OneGoesByMore
  /// The one goes up by what the other goes down by.
  OneIsTurned
  /// The one goes by a time, say, and the other by a number. They could be compared, and it would mean nothing.
  OtherKinds
  /// One row has caused both, so that there are no two ids.
  OneCause
}

///|
fn Level::text(self : Level) -> String {
  match self {
    OneGoesByMore => "one of them goes by more than the other"
    OneIsTurned => "one of them goes up where the other goes down"
    OtherKinds =>
      "what the one goes by is of another kind than what the other goes by"
    OneCause => "one row has caused both"
  }
}

///|
/// Why two turns of one place cannot be compared, if that is so. What of the kind of one is not known is not
/// said to be of the kind of the other.
fn level(p : @plan.LinePlan, q : @plan.LinePlan) -> Level? {
  guard p.by.length() == q.by.length() else { return Some(OneGoesByMore) }
  for k, by in p.by {
    let other = q.by[k]
    guard by.1 == other.1 else { return Some(OneIsTurned) }
    guard by.0 != other.0 else { continue }
    guard (kind_of(by.0), kind_of(other.0)) is (Some(x), Some(y)) && x == y else {
      return Some(OtherKinds)
    }
  }
  None
}

///|
fn kind_of(x : @plan.Ast) -> @plan.TypePlan? {
  match x.type_of(_ => "").map(t => t.bare()) {
    // How many digits are before the point does not matter; those after it do, for a decimal is kept as a
    // whole number of the last of them.
    Some(Decimal(_, n)) => Some(Decimal(0, n))
    found => found
  }
}
