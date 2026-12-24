///|
priv struct Mine {}

///|
impl @rt.Hook for Mine with on_event(_self, k, c) {
  let _ = c.store(k)
  c.read()
}

///|
pub fn go() -> Int {
  @rt.run_hook(Mine::{  }, @lib.open())
}
