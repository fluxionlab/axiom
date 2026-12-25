// `a | b | c` is one in the other, so a condition is as deep as it has parts. Whatever goes through one
// here goes through such a row of parts as a row: there may be thousands, and a function that calls
// itself for each does not come that far.

///|
/// What is joined by this, however it was put together.
fn parts_of(op : @plan.Op, x : @plan.Ast) -> Array[@plan.Ast] {
  let out = []
  let left = [x]
  while left.pop() is Some(x) {
    match x {
      Apply(o, parts) if o == op =>
        for part in parts.rev_iter() {
          left.push(part)
        }
      _ => out.push(x)
    }
  }
  out
}

///|
/// The parts of an operation, those of a row of them all at once.
fn parts_under(op : @plan.Op, parts : Array[@plan.Ast]) -> Array[@plan.Ast] {
  match op {
    And | Or => parts_of(op, Apply(op, parts))
    _ => parts
  }
}

///|
/// Goes through it and every part of it, from the left.
fn each_part(x : @plan.Ast, visit : (@plan.Ast) -> Unit) -> Unit {
  let left = [x]
  while left.pop() is Some(x) {
    visit(x)
    for part in x.parts().rev_iter() {
      left.push(part)
    }
  }
}
