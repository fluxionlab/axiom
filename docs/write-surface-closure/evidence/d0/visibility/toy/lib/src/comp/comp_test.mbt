///|
test "in-module blackbox test may mint the capability" {
  let c = @rt.Ctrl::new()
  c.store(@cap.Kernel::mint()).write(9)
  assert_eq(c.read(), 9)
  assert_eq(@comp.kernel_write(c), 7)
}
