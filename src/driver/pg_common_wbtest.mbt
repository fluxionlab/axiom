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
  assert_eq(
    classify_postgres_error(
      Some("23514"),
      Some("axiom_chk_ledger_sum"),
      None,
      "new row violates check constraint",
    ),
    DriverError::CheckViolation(
      constraint=Some("axiom_chk_ledger_sum"),
      message="new row violates check constraint",
    ),
  )
  assert_eq(
    classify_sqlite_error(275, "CHECK constraint failed: axiom_chk_ledger_sum"),
    DriverError::CheckViolation(
      constraint=Some("axiom_chk_ledger_sum"),
      message="CHECK constraint failed: axiom_chk_ledger_sum",
    ),
  )
  assert_eq(
    classify_sqlite_error(275, "CHECK constraint failed"),
    DriverError::CheckViolation(
      constraint=None,
      message="CHECK constraint failed",
    ),
  )
}

///|
test "whitebox: decode_pg_numeric_text and sqlite shared-scope advisory registry" {
  let d = @core.DecimalValue::from_string("-123456789012.345678")
  assert_eq(
    decode_pg_numeric_text("-123456789012.345678"),
    SqlValue::Decimal(d),
  )
  assert_eq(decode_pg_numeric_text("NaN"), SqlValue::Text("NaN"))
  assert_eq(decode_pg_numeric_text("Infinity"), SqlValue::Text("Infinity"))

  // Shared file scope contention, owner-checked release, and cleanup
  let scope = sqlite_advisory_scope_for_path("/virtual/axiom_wbtest_lock.db")
  assert_eq(scope, "file:/virtual/axiom_wbtest_lock.db")
  assert_true(sqlite_advisory_try_acquire(scope, 777L, 1001L))
  assert_false(sqlite_advisory_try_acquire(scope, 777L, 1002L))
  assert_true(sqlite_advisory_is_held(scope, 777L, 1001L))
  assert_false(sqlite_advisory_is_held(scope, 777L, 1002L))
  // Wrong owner cannot release
  sqlite_advisory_release(scope, 777L, 1002L)
  assert_true(sqlite_advisory_is_held(scope, 777L, 1001L))
  // True owner releases cleanly
  sqlite_advisory_release(scope, 777L, 1001L)
  assert_false(sqlite_advisory_is_held(scope, 777L, 1001L))
  assert_true(sqlite_advisory_try_acquire(scope, 777L, 1002L))
  sqlite_advisory_release(scope, 777L, 1002L)
}
