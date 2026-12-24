///|
test "a number of a condition is the same however it is written" {
  let same = (left : String, right : String) => {
    normalize_sql_predicate("\"f\" = \{left}", dialect=Postgres) ==
    normalize_sql_predicate("(f = \{right})", dialect=Postgres)
  }
  let pairs : Array[(String, String)] = [
    ("1e25", "'10000000000000000000000000'::numeric"),
    ("1e+25", "'10000000000000000000000000'::numeric::double precision"),
    ("1E+25", "'1e+25'::double precision"),
    ("-1e+25", "'-10000000000000000000000000'::numeric"),
    ("1e-7", "0.0000001"),
    ("1e-07", "(0.0000001)::double precision"),
    ("-1.5e-7", "'-0.00000015'::numeric(20,10)"),
    ("-1.5E-07", "-1.5e-07"),
    ("1.50", "01.5"),
    ("100", "1e2"),
    ("0", "-0.0"),
    ("0e5", "0"),
    ("9007199254740993", "'9007199254740993'::bigint"),
  ]
  for pair in pairs {
    assert_eq((pair, same(pair.0, pair.1)), (pair, true))
  }
  let others : Array[(String, String)] = [
    ("1e25", "1e24"),
    ("1e25", "1e-25"),
    ("1e25", "-1e25"),
    ("1e25", "'10000000000000000000000001'::numeric"),
    ("1e-7", "0.000001"),
    ("10", "1"),
    ("0.10", "0.01"),
    ("9007199254740993", "9007199254740992"),
    ("1e25", "'1e25'::text"),
  ]
  for pair in others {
    assert_eq((pair, same(pair.0, pair.1)), (pair, false))
  }
}

///|
test "what follows a number is not a part of it" {
  let text = (sql : String) => normalize_sql_predicate(sql, dialect=Sqlite)
  assert_eq(text("n > 1 - 7"), "n > (1 - 7)")
  assert_eq(text("n IN (1e-7, 2.5e+3, 4)"), "n IN (1e-7, 25e2, 4)")
  assert_eq(text("n > 1e-7 AND m < 2"), "(n > 1e-7 AND m < 2)")
}
