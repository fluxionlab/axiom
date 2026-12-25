///|
/// What an expression comes to when only some of its parts are known, those `known` answers for;
/// `None` where it cannot be told. It never guesses: an answer holds whatever the rest may be.
pub fn Ast::settled(self : Ast, known : (Ast) -> Lit?) -> Lit? {
  if known(self) is Some(v) {
    return Some(v)
  }
  let sub = (x : Ast) => x.settled(known)
  match self {
    Lit(v) => Some(v)
    // Its body speaks of another row, so what is known here says nothing there.
    Held(h) => h.body.settled(_ => None)
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | IsLive(_, _)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_)
    | HowMany(_)
    | Arg(_, _)
    // Left out, it is as if it were not written, and then what stands around it says how it goes.
    | IfGiven(_, _)
    // What is known of the rows at hand says nothing of whether there is another.
    | Beside(_) => None
    Apply(And, [a, b]) => either(sub(a), sub(b), false)
    Apply(Or, [a, b]) => either(sub(a), sub(b), true)
    Apply(Not, [a]) =>
      match sub(a) {
        Some(Bool(v)) => Some(Bool(!v))
        _ => None
      }
    Apply(Equal, [a, b]) =>
      if a == b {
        Some(Bool(true))
      } else {
        match (sub(a), sub(b)) {
          (Some(x), Some(y)) => same(x, y).map(v => Bool(v))
          _ => None
        }
      }
    Apply(In, [a, .. all]) => {
      guard sub(a) is Some(x) else { None }
      let found = all.map(y => {
        match sub(y) {
          Some(y) => same(x, y)
          None => None
        }
      })
      if found.contains(Some(true)) {
        Some(Bool(true))
      } else if found.contains(None) {
        None
      } else {
        Some(Bool(false))
      }
    }
    Apply(Less, [a, b]) =>
      if a == b {
        Some(Bool(false))
      } else {
        match (sub(a), sub(b)) {
          (Some(Int(x)), Some(Int(y))) | (Some(Span(x)), Some(Span(y))) =>
            Some(Bool(x < y))
          _ => None
        }
      }
    Apply(AtMost, [a, b]) =>
      if a == b {
        Some(Bool(true))
      } else {
        match (sub(a), sub(b)) {
          (Some(Int(x)), Some(Int(y))) | (Some(Span(x)), Some(Span(y))) =>
            Some(Bool(x <= y))
          _ => None
        }
      }
    Apply(IsNone, [a]) => sub(a).map(v => Bool(v is NoValue))
    Apply(There, [a]) =>
      match sub(a) {
        Some(NoValue) => None
        v => v
      }
    Apply(Known(if_none), [a, b]) =>
      match sub(a) {
        Some(NoValue) => Some(Bool(if_none))
        Some(_) => sub(b)
        None =>
          if sub(b) == Some(Bool(if_none)) {
            Some(Bool(if_none))
          } else {
            None
          }
      }
    Apply(UnlessErased(if_erased), [_, b]) =>
      if sub(b) == Some(Bool(if_erased)) {
        Some(Bool(if_erased))
      } else {
        None
      }
    Apply(OrElse, [a, d]) =>
      match sub(a) {
        Some(NoValue) => sub(d)
        v => v
      }
    Apply(If, [c, a, b]) =>
      match sub(c) {
        Some(Bool(true)) => sub(a)
        Some(Bool(false)) => sub(b)
        _ => {
          let (x, y) = (sub(a), sub(b))
          if x == y {
            x
          } else {
            None
          }
        }
      }
    Apply(_, _) => None
  }
}

///|
/// `end` on either side settles it.
fn either(a : Lit?, b : Lit?, end : Bool) -> Lit? {
  if a == Some(Bool(end)) || b == Some(Bool(end)) {
    Some(Bool(end))
  } else if a is Some(_) && b is Some(_) {
    Some(Bool(!end))
  } else {
    None
  }
}

///|
/// Whether two known values are the same. 1.0 and 1.00 are, and are written differently.
fn same(a : Lit, b : Lit) -> Bool? {
  if a == b {
    Some(true)
  } else if a is Decimal(_, _) {
    None
  } else {
    Some(false)
  }
}
