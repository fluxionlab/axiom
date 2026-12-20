///|
pub(all) struct Store {
  mut n : Int
}

///|
pub fn Store::write(self : Store, v : Int) -> Unit {
  self.n = v
}

///|
pub fn free_write(s : Store, v : Int) -> Unit {
  s.n = v
}
