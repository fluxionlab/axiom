// PostgreSQL text holds no NUL. What is given with one is refused before
// anything is sent, not cut at the NUL: a value cut short is another value, and
// a condition or a key cut short names another row.

///|
async fn nul_outcome(run : async () -> Unit raise Error) -> String {
  run() catch {
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      return "\{sqlstate.unwrap_or("none")} \{message.contains("beyond")}"
    _ => return "another error"
  }
  "done"
}

///|
async test "text with a NUL is refused by the PostgreSQL driver, and what runs goes on" {
  let _ : Unit = @driver.with_isolated_pg_db("nul_text", max_connections=1, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let row = "SELECT id, v FROM t ORDER BY id"
    ignore(db.execute("CREATE TABLE t (id TEXT PRIMARY KEY, v TEXT)", []))
    ignore(
      db.execute("INSERT INTO t VALUES ($1, $2)", [Text("a"), Text("one")]),
    )
    let cut : @driver.SqlValue = Text("a\u{0}beyond")
    let statements : Array[(String, Array[@driver.SqlValue])] = [
      ("INSERT INTO t VALUES ($1, $2)", [Text("b"), cut]),
      ("INSERT INTO t VALUES ($2, $1)", [Text("two"), cut]),
      ("UPDATE t SET v = $1 WHERE id = $2", [Text("two"), cut]),
      ("UPDATE t SET v = $2 WHERE id = $1", [Text("a"), cut]),
      ("DELETE FROM t WHERE id = $1", [cut]),
      ("SELECT v FROM t WHERE id = $1", [cut]),
      ("DELETE FROM t \u{0} WHERE id = 'beyond'", []),
      ("SELECT v FROM t WHERE id = 'a\u{0}beyond'", []),
    ]
    let before = db.query(row, [])
    for statement in statements {
      let (sql, params) = statement
      let told = [
        nul_outcome(async fn() { ignore(db.execute(sql, params)) }),
        nul_outcome(async fn() { ignore(db.query(sql, params)) }),
      ]
      assert_eq((sql, told), (sql, ["22021 false", "22021 false"]))
      assert_eq((sql, db.query(row, [])), (sql, before))
    }
    // Nothing was sent, so the transaction is as good as before.
    @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
      for statement in statements {
        let (sql, params) = statement
        let told = nul_outcome(async fn() { ignore(tx.execute(sql, params)) })
        assert_eq((sql, told), (sql, "22021 false"))
      }
      ignore(tx.execute("UPDATE t SET v = $1", [Text("two")]))
    })
    assert_eq(db.query(row, []).map(r => r.values), [[Text("a"), Text("two")]])
  })
}

///|
async test "an address with a NUL opens no other PostgreSQL database" {
  let base = @driver.test_pg_base_url()
  let told = try {
    let pg = @driver.PostgresDriver::open(base + "\u{0}beyond")
    let db : &@driver.DatabaseDriver = pg
    db.close()
    "opened"
  } catch {
    @driver.DriverError::ConnectionFailed(message) =>
      "refused \{message.contains("NUL")}"
    _ => "another error"
  }
  assert_eq(told, "refused true")
}
