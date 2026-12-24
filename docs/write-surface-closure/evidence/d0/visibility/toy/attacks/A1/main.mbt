///|
pub fn go() -> Int {
  let c = @lib.open()
  let _ = c.store(@cap.Kernel::mint())
  c.read()
}
