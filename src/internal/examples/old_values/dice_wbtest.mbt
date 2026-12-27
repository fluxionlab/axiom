///|
/// The same numbers for the same seed, wherever it is run.
priv struct Dice {
  mut at : UInt64
}

///|
fn Dice::new(seed : Int32, apart : UInt64) -> Dice {
  // Seeds that are neighbours begin far apart and with nothing in common: a number that is gone on with in the
  // same way keeps the difference to its neighbour, and then whole kinds of cases are missing in a run of them.
  let mut z = ((seed.to_uint64() << 32) ^ apart) + 0x9E3779B97F4A7C15UL
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  let dice : Dice = { at: z ^ (z >> 31), }
  for _ in 0..<5 {
    ignore(dice.roll(7))
  }
  dice
}

///|
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.at = self.at * 6364136223846793005UL + 1442695040888963407UL
  ((self.at >> 33) % n.to_uint64()).to_int()
}

///|
fn[T] Array::remove_by(self : Array[T], is_it : (T) -> Bool) -> Unit {
  if self.search_by(is_it) is Some(i) {
    ignore(self.remove(i))
  }
}
