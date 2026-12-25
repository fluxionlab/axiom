///|
/// Everything that can start a dispatch, with the tree of what it can cause and what it holds for
/// that. `program.roots` and `program.doors` are what this gives; it reads neither.
pub fn roots(program : @plan.Program) -> Array[@plan.RootPlan] {
  abort("not written yet")
}

///|
/// Which doors stand where, seen over all the roots: a door is for two who may come at once.
pub fn doors(roots : Array[@plan.RootPlan]) -> Array[@plan.DoorPlan] {
  abort("not written yet")
}

///|
/// The table of 3.3 as one function: how strongly for this reason. `changes`: a column that is asked
/// can change. `strong`: a column that is written decides whether somebody counts as a caller.
pub fn strength(
  why : @plan.Why,
  changes~ : Bool,
  strong~ : Bool,
) -> @plan.Strength {
  abort("not written yet")
}
