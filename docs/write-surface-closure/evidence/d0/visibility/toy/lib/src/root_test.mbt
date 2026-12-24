///|
test "root-package blackbox test mints through a test-only import" {
  let c = @lib.open()
  c.store(@cap.Kernel::mint()).write(3)
  assert_eq(c.read(), 3)
}
