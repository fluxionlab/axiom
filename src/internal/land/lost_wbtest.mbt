///|
test "a lost connection is one whoever tells it, and a statement that is refused is none" {
  let secret = "Key (phone)=(555) already exists"
  for dialect in [@driver.Dialect::Sqlite, Postgres] {
    let tables = Tables::new(@plan.Program::empty(), dialect)
    let of = (error : @driver.DriverError) => {
      (told_as(tables.stop_of(error)), told_as(@run.stop_of(error)))
    }
    let lost = "again: the connection was lost"
    assert_eq(of(ConnectionFailed(secret)), (lost, lost))
    for code in ["08000", "08003", "08006", "57P01", "57P02", "57P03"] {
      assert_eq(
        (code, of(QueryFailed(sqlstate=Some(code), message=secret))),
        (code, (lost, lost)),
      )
    }
    for code in ["42P01", "57014", "57P04", "53100", "XX000"] {
      assert_eq(
        of(QueryFailed(sqlstate=Some(code), message=secret)),
        (
          "broken: the database refused a statement with SQLSTATE \{code}",
          "broken: the database: \{code}",
        ),
      )
    }
    assert_eq(
      of(QueryFailed(sqlstate=None, message=secret)),
      (
        "broken: the database refused a statement", "broken: the database: a statement failed",
      ),
    )
  }
}
