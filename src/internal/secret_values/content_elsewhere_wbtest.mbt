///|
test "a content that is read many times is kept once, also of two that are put together" {
  let read = () => {
    let known = SecretValues::new()
    for _ in 0..<600 {
      known.add_kept_elsewhere(["blob:1", "{}"], b"the paper")
    }
    known
  }
  let known = read()
  assert_eq(known.elsewhere.length(), 1)
  let copied = known.copy()
  known.append(read())
  assert_eq(known.elsewhere.length(), 1)
  known.add_kept_elsewhere(["blob:2", "{}"], b"the memo")
  assert_eq(known.elsewhere.length(), 2)
  assert_eq(copied.elsewhere.length(), 1)
  assert_true(!copied.is_empty())
  copied.add(Text("blob:1"))
  assert_eq(copied.redact("the paper"), "[REDACTED]")
  copied.clear()
  assert_true(copied.is_empty())
  copied.append(known)
  assert_eq(copied.elsewhere.length(), 2)
}
