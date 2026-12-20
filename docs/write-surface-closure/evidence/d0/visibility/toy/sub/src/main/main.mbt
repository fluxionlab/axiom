///|
pub fn go() -> Int {
  let c = @lib.open()
  c.store(@cap.Kernel::mint()).write(1)
  c.read()
}
