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

///|
test "a code has the length and the letters asked for, all of them as often" {
  let counts : Map[Char, Int32] = Map([])
  for _ in 0..<3000 {
    let code = @random.code(10, "abcdefghij").unwrap()
    assert_eq(code.length(), 10)
    for c in code {
      counts[c] = counts.get(c).unwrap_or(0) + 1
    }
  }
  // 30000 letters, 3000 of each expected; the spread is about 52.
  assert_eq(counts.length(), 10)
  for _, n in counts {
    assert_true(n > 2600 && n < 3400)
  }
  assert_true(@random.code(4, "a") is None)
  assert_true(@random.code(4, "aab") is None)
  assert_true(@random.code(0, "ab") is None)
}
