///|
test "whitebox: postgres SQLSTATE exact classification (40001, 40P01, 55P03, 23505+constraint, 23502+column, 23503)" {
  assert_eq(
    classify_postgres_error(Some("40001"), None, None, "ser"),
    DriverError::RetryableConflict(sqlstate=Some("40001"), message="ser"),
  )
  assert_eq(
    classify_postgres_error(Some("40P01"), None, None, "dl"),
    DriverError::RetryableConflict(sqlstate=Some("40P01"), message="dl"),
  )
  assert_eq(
    classify_postgres_error(Some("55P03"), None, None, "lock"),
    DriverError::RetryableConflict(sqlstate=Some("55P03"), message="lock"),
  )
  assert_eq(
    classify_postgres_error(Some("23505"), Some("uq_name"), None, "dup"),
    DriverError::UniqueViolation(constraint=Some("uq_name"), message="dup"),
  )
  assert_eq(
    classify_postgres_error(Some("23502"), None, Some("col_x"), "nn"),
    DriverError::NotNullViolation(column=Some("col_x"), message="nn"),
  )
  assert_eq(
    classify_postgres_error(Some("23503"), None, None, "fk"),
    DriverError::ForeignKeyViolation(message="fk"),
  )
}
