///|
/// What `commit` raises once a statement of the transaction has failed and the failure was
/// caught: every conflict the driver tells from other failures stays one, with its code, so that
/// the transaction is run again; and the error does not repeat what the first one said. An
/// application may redact a value from its own errors, not from this one.
async test "commit: every conflict stays one, and no text of the failure is repeated" {
  @driver.with_isolated_pg_db("commit_conflicts", max_connections=1, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let said = []
    for state in ["40001", "40P01", "55P03", "22023"] {
      let tx = db.begin_transaction(ReadCommitted)
      let first = try {
        let _ = tx.execute(
          "DO $$ BEGIN RAISE EXCEPTION 'a private value' USING ERRCODE = '" +
          state +
          "'; END $$",
          [],
        )
        "nothing"
      } catch {
        QueryFailed(message~, ..) | RetryableConflict(message~, ..) => message
        _ => ""
      }
      // It is there to be repeated
      assert_true(first.contains("a private value"))
      let (told, text) = try {
        db.commit(tx)
        ("returned", "")
      } catch {
        RetryableConflict(sqlstate~, message~) =>
          ("conflict " + sqlstate.unwrap_or("-"), message)
        QueryFailed(sqlstate~, message~) =>
          ("failed " + sqlstate.unwrap_or("-"), message)
        _ => ("another error", "")
      }
      said.push((state, told, text.contains("a private value")))
    }
    assert_eq(said, [
      ("40001", "conflict 40001", false),
      ("40P01", "conflict 40P01", false),
      ("55P03", "conflict 55P03", false),
      ("22023", "failed 25P02", false),
    ])
  })
}
