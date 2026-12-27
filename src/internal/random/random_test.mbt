///|
test "ids do not come twice, and are of one length" {
  let seen : Map[String, Unit] = Map([])
  for _ in 0..<1000 {
    let id = @random.id()
    assert_eq(id.length(), 32)
    seen[id] = ()
  }
  assert_eq(seen.length(), 1000)
}
