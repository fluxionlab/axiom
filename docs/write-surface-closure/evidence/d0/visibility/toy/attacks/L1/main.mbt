///|
pub fn go() -> Int {
  let c = @lib.open()
  let _ = c.store(@rt.leak_cap())
  c.read()
}
