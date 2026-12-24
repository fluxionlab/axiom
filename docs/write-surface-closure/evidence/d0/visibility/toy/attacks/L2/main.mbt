///|
pub fn go() -> Int {
  let c = @lib.open()
  let l = @rt.Leaky::new()
  let _ = c.store(l.cap)
  c.read()
}
