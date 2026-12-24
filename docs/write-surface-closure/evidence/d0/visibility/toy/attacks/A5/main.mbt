///|
pub fn go() -> Int {
  let c = @lib.open()
  let _ = c.store(Kernel::mint())
  c.read()
}
