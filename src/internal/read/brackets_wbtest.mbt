///|
test "an expression stands in brackets of its own, once" {
  for
    one in [
      ("r.\"a\"", "r.\"a\""),
      ("a = b", "(a = b)"),
      ("(a = b)", "(a = b)"),
      // It begins with a bracket and ends with one, and they are not the same.
      ("(a = b) = (c = d)", "((a = b) = (c = d))"),
      ("(a = ')') = (b)", "((a = ')') = (b))"),
      ("(a = '(')", "(a = '(')"),
      ("(a = 'it''s )')", "(a = 'it''s )')"),
      ("(r.\"a)\" = b) = (c)", "((r.\"a)\" = b) = (c))"),
      ("(SELECT 1) + (SELECT 2)", "((SELECT 1) + (SELECT 2))"),
    ] {
    assert_eq(closed(one.0), one.1)
  }
}
