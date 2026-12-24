///|
pub fn kernel_write(c : @rt.Ctrl) -> Int32 {
  c.store(@cap.Kernel::mint()).write(7)
  c.read()
}
