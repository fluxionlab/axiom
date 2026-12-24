// Neither database holds text with half a surrogate pair: UTF-8 has no form
// for it. Such text is refused before anything is sent, on every driver alike.
// Before that, encoding it ended a native process, and js stored U+FFFD in its
// place. The cases are tests of their own, as each used to end the process.

///|
fn units(codes : Array[Int32]) -> String {
  let out = StringBuilder()
  for code in codes {
    out.write_char(code.unsafe_to_char())
  }
  out.to_string()
}

///|
/// Text with a half at its start, inside, and at its end; either half, and the
/// two of them in the wrong order.
fn halves() -> Array[String] {
  [
    units([0xD800, 0x78]),
    units([0x61, 0xD83D, 0x78]),
    units([0x61, 0xDBFF]),
    units([0xDC00]),
    units([0x61, 0xDFFF, 0x78]),
    units([0xDE00, 0xD83D]),
    units([0xD83D, 0xD83D, 0xDE00]),
    units([0xD83D, 0xDE00, 0xDE00]),
    "a long text without it for some while, 中文 and 😀, and then " +
    units([0xD83D]),
  ]
}

///|
/// Text next to it that both databases hold.
fn wholes() -> Array[String] {
  [
    "",
    "plain",
    "中文 é ß",
    units([0xD83D, 0xDE00]),
    "a😀😀b",
    "\u{10000}\u{10FFFF}",
    "\u{D7FF}\u{E000}\u{FFFD}\u{FFFF}",
  ]
}

///|
/// How a refusal reads: its SQLSTATE, and whether its text repeats a half.
async fn half_outcome(run : async () -> Unit raise Error) -> String {
  run() catch {
    @driver.DriverError::QueryFailed(sqlstate~, message~) => {
      let told = message.iter().any(c => c.to_int() is (0xD800..<=0xDFFF))
      return "\{sqlstate.unwrap_or("none")} \{told}"
    }
    _ => return "another error"
  }
  "done"
}

///|
async fn refuses_halves(db : &@driver.DatabaseDriver) -> Unit {
  let d = db.dialect()
  let (p1, p2) = (d.placeholder(1), d.placeholder(2))
  let read = "SELECT id, v FROM t ORDER BY id"
  ignore(db.execute("CREATE TABLE t (id TEXT PRIMARY KEY, v TEXT)", []))
  ignore(
    db.execute("INSERT INTO t VALUES (\{p1}, \{p2})", [Text("a"), Text("one")]),
  )
  let before = db.query(read, [])
  let statements : Array[(String, Array[@driver.SqlValue])] = []
  for half in halves() {
    statements.push(
      ("INSERT INTO t VALUES (\{p1}, \{p2})", [Text("b"), Text(half)]),
    )
    statements.push(
      ("UPDATE t SET v = \{p1} WHERE id = \{p2}", [Text("two"), Text(half)]),
    )
    statements.push(("DELETE FROM t WHERE id = \{p1}", [Text(half)]))
    statements.push(("SELECT v FROM t WHERE id = \{p1}", [Text(half)]))
    statements.push(("SELECT v FROM t WHERE id = '\{half}'", []))
  }
  for statement in statements {
    let (sql, params) = statement
    let told = [
      half_outcome(async fn() { ignore(db.execute(sql, params)) }),
      half_outcome(async fn() { ignore(db.query(sql, params)) }),
    ]
    assert_eq(told, ["22021 false", "22021 false"])
    assert_eq(db.query(read, []), before)
  }
  // Nothing was sent, so the transaction is as good as before.
  @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
    for statement in statements {
      let (sql, params) = statement
      let told = [
        half_outcome(async fn() { ignore(tx.execute(sql, params)) }),
        half_outcome(async fn() { ignore(tx.query(sql, params)) }),
      ]
      assert_eq(told, ["22021 false", "22021 false"])
    }
    ignore(tx.execute("UPDATE t SET v = \{p1}", [Text("two")]))
  })
  assert_eq(db.query(read, []).map(r => r.values), [[Text("a"), Text("two")]])
}

///|
async fn keeps_wholes(db : &@driver.DatabaseDriver) -> Unit {
  let d = db.dialect()
  let (p1, p2) = (d.placeholder(1), d.placeholder(2))
  ignore(db.execute("CREATE TABLE w (id TEXT PRIMARY KEY, v TEXT)", []))
  for whole in wholes() {
    ignore(
      db.execute("INSERT INTO w VALUES (\{p1}, \{p2})", [
        Text(whole),
        Text(whole),
      ]),
    )
    let by_param = db.query("SELECT id, v FROM w WHERE id = \{p1}", [
      Text(whole),
    ])
    let by_text = db.query("SELECT id, v FROM w WHERE id = '\{whole}'", [])
    let row : Array[@driver.SqlValue] = [Text(whole), Text(whole)]
    assert_eq(by_param.map(r => r.values), [row])
    assert_eq(by_text.map(r => r.values), [row])
  }
}

///|
async test "SQLite: half a surrogate pair is refused, and what runs goes on" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  refuses_halves(db)
  db.close()
}

///|
async test "PostgreSQL: half a surrogate pair is refused, and what runs goes on" {
  let _ : Unit = @driver.with_isolated_pg_db("half_pair", max_connections=1, async fn(
    pg,
  ) {
    refuses_halves(pg)
  })
}

///|
async test "whole surrogate pairs and what lies next to them are stored as given" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  keeps_wholes(db)
  db.close()
  let _ : Unit = @driver.with_isolated_pg_db("whole_pair", async fn(pg) {
    keeps_wholes(pg)
  })
}

///|
test "SQLite: a path with half a surrogate pair opens no file" {
  let told = try {
    let path = "file:" + units([0xD83D]) + "?mode=memory"
    let lite = @driver.SqliteDriver::open(path)
    ignore(lite)
    "opened"
  } catch {
    @driver.DriverError::ConnectionFailed(message) =>
      "refused \{message.contains("half a surrogate pair")}"
    _ => "another error"
  }
  assert_eq(told, "refused true")
}

///|
async test "PostgreSQL: an address with half a surrogate pair opens no database" {
  let base = @driver.test_pg_base_url()
  let told = try {
    let pg = @driver.PostgresDriver::open(base + units([0xD83D]))
    let db : &@driver.DatabaseDriver = pg
    db.close()
    "opened"
  } catch {
    @driver.DriverError::ConnectionFailed(message) =>
      "refused \{message.contains("half a surrogate pair")}"
    _ => "another error"
  }
  assert_eq(told, "refused true")
}

///|
/// Looking such a name up ended a native process; on js there was no such variable.
test "no environment variable has a name with half a surrogate pair" {
  for half in halves() {
    assert_true(@driver.get_env(half) is None)
    assert_true(@driver.get_env("PATH" + half) is None)
  }
  assert_true(@driver.get_env("PATH") is Some(_))
  assert_true(@driver.get_env("AXIOM_UNSET_😀") is None)
}
