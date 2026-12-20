///|
pub struct Ctrl {
  priv store : @guts.Store
  pub_store : @guts.Store
}

///|
pub struct Handle {
  priv x : Int
}

///|
pub fn Ctrl::new() -> Ctrl {
  { store: { n: 0 }, pub_store: { n: 0 } }
}

///|
/// Token-gated accessor.
pub fn Ctrl::store(self : Ctrl, _cap : @cap.Kernel) -> @guts.Store {
  self.store
}

///|
/// Ungated accessor returning an internal-package type.
pub fn Ctrl::leak(self : Ctrl) -> @guts.Store {
  self.store
}

///|
pub fn Ctrl::read(self : Ctrl) -> Int {
  self.store.n
}
