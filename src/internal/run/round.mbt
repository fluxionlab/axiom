///|
/// Whether a loop has been told to stop. Whoever does a round looks at it before it takes up the
/// next piece of work, never in the middle of one.
pub struct Halt {
  priv mut asked : Bool
}

///|
pub fn Halt::new() -> Halt {
  { asked: false, }
}

///|
pub fn Halt::ask(self : Halt) -> Unit {
  self.asked = true
}

///|
pub fn Halt::asked(self : Halt) -> Bool {
  self.asked
}

///|
/// What one round of a loop has done.
#derive(Eq, Debug)
pub(all) struct Round {
  did : Int32
  /// There is more to do right now.
  more : Bool
  /// Nothing before this moment, as far as it knows.
  next_at : Int64?
}
