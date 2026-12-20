///|
pub fn go() -> Int {
  let c = @lib.open()
  let _ = c.store(@rt.Kernel::mint())
  c.read()
}
