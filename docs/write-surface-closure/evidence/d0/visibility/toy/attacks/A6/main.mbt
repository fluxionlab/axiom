///|
pub fn go() -> Int {
  let c = @lib.open()
  let _ = c.store(@lib/internal/cap.Kernel::mint())
  c.read()
}
