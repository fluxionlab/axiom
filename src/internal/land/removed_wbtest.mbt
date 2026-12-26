// What a statement that takes rows away can still tell of them.

///|
/// On PostgreSQL the parts of one statement all see what was there when it began: a row that goes is
/// told as it was last, a change of the same transaction included, with the rule and the dispatch that
/// are given to the statement. SQLite takes no such statement, and is told in one before.
async fn a_removal_tells_what_goes(driver : &@driver.DatabaseDriver) -> Unit {
  let run = async fn(tx : &@driver.TransactionConn, sql : String) {
    let _ = tx.execute(sql, [])
  }
  let told = within(driver, tx => {
    run(tx, "CREATE TEMP TABLE job(id text PRIMARY KEY, state text, n bigint)")
    run(
      tx, "CREATE TEMP TABLE told(event text, id text, col text, was text, rule text)",
    )
    run(
      tx, "INSERT INTO job VALUES ('r1', 'on', 1), ('r2', NULL, 2), ('r3', 'on', 3)",
    )
    run(tx, "UPDATE job SET n = n + 10 WHERE id = 'r1'")
    let w = match tx.dialect() {
      Postgres =>
        "w(id, rule) AS (VALUES ($1::text, $4::text), ($2::text, $5::text))"
      Sqlite => "w(id, rule) AS (VALUES (?1, ?4), (?2, ?5))"
    }
    let event = match tx.dialect() {
      Postgres => "$3::text"
      Sqlite => "?3"
    }
    let tell = ["state", "n"]
      .map(c => {
        "SELECT \{event}, t.id, '\{c}', CAST(t.\{c} AS text), w.rule FROM w JOIN job t ON t.id = w.id"
      })
      .join(" UNION ALL ")
    let sent : Array[@driver.SqlValue] = [
      Text("r1"),
      Text("r2"),
      Text("e9"),
      Text("close"),
      Text("drop"),
    ]
    let drop = "DELETE FROM job WHERE id IN (SELECT id FROM w)"
    let done = match tx.dialect() {
      Postgres =>
        tx.execute("WITH \{w}, log AS (INSERT INTO told \{tell}) \{drop}", sent)
      Sqlite => {
        let _ = tx.execute("WITH \{w} INSERT INTO told \{tell}", sent)
        tx.execute("WITH \{w} \{drop}", sent)
      }
    }
    assert_eq(done.rows_affected, 2L)
    tx.query("SELECT * FROM told ORDER BY id, col", []).map(r => r.values)
  })
  assert_eq(told, [
    [Text("e9"), Text("r1"), Text("n"), Text("11"), Text("close")],
    [Text("e9"), Text("r1"), Text("state"), Text("on"), Text("close")],
    [Text("e9"), Text("r2"), Text("n"), Text("2"), Text("drop")],
    [Text("e9"), Text("r2"), Text("state"), Null, Text("drop")],
  ])
}

///|
async test "sqlite: a row that goes is told as it was last" {
  on_sqlite(a_removal_tells_what_goes)
}

///|
async test "postgres: the statement that takes rows away tells each as it was last" {
  on_postgres(a_removal_tells_what_goes)
}
