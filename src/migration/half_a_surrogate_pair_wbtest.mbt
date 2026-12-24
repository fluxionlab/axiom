///|
/// A database refuses text with half a surrogate pair, and PostgreSQL a NUL.
/// Why a run failed is told by an application's error, which may have either: a
/// run whose failure is not recorded stays `Running`, and is resumed.
async test "a migration's failure told with half a surrogate pair or a NUL is recorded" {
  let half = StringBuilder()
  half.write_string("no such row\u{0} ")
  half.write_char((0xD83D).unsafe_to_char())
  let check = async fn(driver : &@driver.DatabaseDriver) {
    let run = begin_or_resume_migration_run(driver, "target", "diff", 1L)
    finish_migration_run(
      driver,
      run.id,
      Failed,
      2L,
      error_message=Some(half.to_string()),
    )
    let recorded = load_latest_migration_run(driver).unwrap()
    assert_eq(recorded.status, Failed)
    assert_eq(recorded.error_message, Some("no such row\u{FFFD} \u{FFFD}"))
  }
  check(@driver.SqliteDriver::open_memory())
  @driver.with_isolated_pg_db("migration_half_pair", async fn(pg) { check(pg) })
}
