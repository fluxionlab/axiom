///|
pub(all) struct Store {
  mut n : Int32
}

///|
pub fn Store::write(self : Store, v : Int32) -> Unit {
  self.n = v
}

///|
pub fn free_write(s : Store, v : Int32) -> Unit {
  s.n = v
}
