///|
/// `commit` returns where the database has committed, and only there. Once a statement has
/// failed, PostgreSQL answers `COMMIT` by rolling back, and reports no error.

///|
async fn commit_rows(db : &@driver.DatabaseDriver) -> Int32 {
  db.query("SELECT id FROM commit_probe", []).length()
}

///|
/// The server process behind the connection of `tx`.
async fn commit_backend(tx : &@driver.TransactionConn) -> @driver.SqlValue? {
  tx.query("SELECT pg_backend_pid() AS pid", [])[0].get("pid")
}

///|
async fn commit_said(
  db : &@driver.DatabaseDriver,
  tx : &@driver.TransactionConn,
) -> String {
  try {
    db.commit(tx)
    "returned"
  } catch {
    QueryFailed(sqlstate~, ..) => "failed " + sqlstate.unwrap_or("-")
    RetryableConflict(sqlstate~, ..) => "conflict " + sqlstate.unwrap_or("-")
    _ => "another error"
  }
}

///|
/// Whether `sql` fails in `tx`; the error is caught, as an application may.
async fn commit_fails(tx : &@driver.TransactionConn, sql : String) -> Bool {
  try {
    let _ = tx.execute(sql, [])
    false
  } catch {
    _ => true
  }
}

///|
let commit_conflict : String =
  #|DO $$ BEGIN RAISE EXCEPTION 'conflict' USING ERRCODE = '40001'; END $$

///|
/// A conflict that was caught is still one: the transaction can be run again. Any other failure
/// is not.
async test "commit: answered by a rollback, it is an error" {
  @driver.with_isolated_pg_db("commit_rolled_back", max_connections=1, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute("CREATE TABLE commit_probe (id INTEGER PRIMARY KEY)", [])
    let wrong : Array[String] = []
    let wrong_type = "SELECT id FROM commit_probe WHERE id = 'text'"
    let same_key = "INSERT INTO commit_probe VALUES (1)"
    for
      cell in [
        ("a statement", [wrong_type], "failed 25P02"),
        ("a unique key", [same_key], "failed 25P02"),
        ("a conflict", [commit_conflict], "conflict 40001"),
        // The first one is why the transaction cannot commit; the next is refused for it
        (
          "a conflict, then a statement",
          [commit_conflict, wrong_type],
          "conflict 40001",
        ),
        (
          "a statement, then a conflict",
          [wrong_type, commit_conflict],
          "failed 25P02",
        ),
      ] {
      let (name, statements, want) = cell
      let tx = db.begin_transaction(ReadCommitted)
      let backend = commit_backend(tx)
      let _ = tx.execute("INSERT INTO commit_probe VALUES (1)", [])
      for sql in statements {
        assert_true(commit_fails(tx, sql))
      }
      let told = commit_said(db, tx)
      // The only connection there is came back, and it is the same one, in no transaction and
      // with nothing left of the failure
      let next = db.begin_transaction(ReadCommitted)
      let same = commit_backend(next) == backend
      let next_told = commit_said(db, next)
      let got = "\{told}; rows \{commit_rows(db)}; the same connection \{same}; the next one \{next_told}"
      if got !=
        "\{want}; rows 0; the same connection true; the next one returned" {
        wrong.push(name + ": " + got)
      }
    }
    assert_eq(wrong.join("\n"), "")
  })
}

///|
async test "commit: through with_transaction, a rollback is an error too" {
  @driver.with_isolated_pg_db("commit_helper", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute("CREATE TABLE commit_probe (id INTEGER PRIMARY KEY)", [])
    let told = try {
      @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
        let _ = tx.execute("INSERT INTO commit_probe VALUES (1)", [])
        let _ = commit_fails(tx, "SELECT 1 / 0")
      })
      "returned"
    } catch {
      _ => "raised"
    }
    assert_eq((told, commit_rows(db)), ("raised", 0))
  })
}

///|
/// What went back to a savepoint is no longer in the way, nor is it what a later failure is
/// told as.
async test "commit: a failure rolled back to its savepoint does not count" {
  @driver.with_isolated_pg_db("commit_savepoint", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute("CREATE TABLE commit_probe (id INTEGER PRIMARY KEY)", [])
    let up_to_savepoint = async fn(id : String) {
      let tx = db.begin_transaction(Serializable)
      let _ = tx.execute("INSERT INTO commit_probe VALUES (" + id + ")", [])
      tx.savepoint("sp")
      assert_true(commit_fails(tx, commit_conflict))
      tx.rollback_to_savepoint("sp")
      tx
    }
    let tx = up_to_savepoint("1")
    assert_eq((commit_said(db, tx), commit_rows(db)), ("returned", 1))
    let tx = up_to_savepoint("2")
    assert_true(commit_fails(tx, "SELECT 1 / 0"))
    assert_eq((commit_said(db, tx), commit_rows(db)), ("failed 25P02", 1))
  })
}

///|
/// SQLite ends the transaction by itself after some failures. Its `COMMIT` then is an error.
async test "commit: SQLite has rolled back by itself, and it is an error" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute("CREATE TABLE commit_probe (id INTEGER PRIMARY KEY)", [])
  let told = try {
    @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
      let _ = tx.execute("INSERT INTO commit_probe VALUES (1)", [])
      assert_true(
        commit_fails(tx, "INSERT OR ROLLBACK INTO commit_probe VALUES (1)"),
      )
    })
    "returned"
  } catch {
    _ => "raised"
  }
  assert_eq((told, commit_rows(db)), ("raised", 0))
  // The driver can go on
  @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
    let _ = tx.execute("INSERT INTO commit_probe VALUES (2)", [])
  })
  assert_eq(commit_rows(db), 1)
  db.close()
}
