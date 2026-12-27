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
fn text_of(level : @order.Level) -> String {
  match level {
    OneGoesByMore => "one of them goes by more than the other"
    OneIsTurned => "one of them goes up where the other goes down"
    OtherKinds =>
      "what the one goes by is of another kind than what the other goes by"
    OneCause => "one row has caused both"
  }
}
