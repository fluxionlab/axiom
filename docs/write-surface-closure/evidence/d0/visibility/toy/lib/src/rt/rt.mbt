///|
pub struct Ctrl {
  priv store : @guts.Store
  pub_store : @guts.Store
}

///|
pub struct Handle {
  priv x : Int32
}

///|
pub fn Ctrl::new() -> Ctrl {
  { store: { n: 0, }, pub_store: { n: 0, }, }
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
pub fn Ctrl::read(self : Ctrl) -> Int32 {
  self.store.n
}

///|
/// Deliberate leaks, to learn which shapes the acceptance predicate must forbid.
pub struct Leaky {
  cap : @cap.Kernel
}

///|
pub fn Leaky::new() -> Leaky {
  { cap: @cap.Kernel::mint(), }
}

///|
pub fn leak_cap() -> @cap.Kernel {
  @cap.Kernel::mint()
}

///|
pub fn with_cap(f : (@cap.Kernel) -> Int32) -> Int32 {
  f(@cap.Kernel::mint())
}

///|
pub(open) trait Hook {
  fn on_event(Self, @cap.Kernel, Ctrl) -> Int32
}

///|
pub fn run_hook(h : &Hook, c : Ctrl) -> Int32 {
  h.on_event(@cap.Kernel::mint(), c)
}

///|
pub using @cap {type Kernel}
