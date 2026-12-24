///|
priv suberror TestSentinelError {
  Boom(String)
}

///|
async test "sqlite driver round-trips all SqlValue types including Int64 boundaries UTF-8 and Bytes" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(db.dialect(), @driver.Dialect::Sqlite)
  assert_true(db.capabilities().supports_savepoints)
  let _ = db.execute(
    "CREATE TABLE items (id INTEGER PRIMARY KEY, big INTEGER, flt REAL, txt TEXT, flag INTEGER, raw BLOB, opt TEXT)",
    [],
  )
  let max_i64 = 9223372036854775807L
  let min_i64 = -9223372036854775808L
  let above_53 = 9007199254740993L
  let below_53 = -9007199254740993L
  let empty_blob = Bytes::from_array([])
  let bin_blob = Bytes::from_array([b'\x00', b'\x01', b'\x7f', b'\x80', b'\xff'])
  let utf8_text = "Axiom 事务引擎 🚀 — '; DROP TABLE items; --"

  let r1 = db.execute(
    "INSERT INTO items (id, big, flt, txt, flag, raw, opt) VALUES (?, ?, ?, ?, ?, ?, ?)",
    [
      @driver.SqlValue::Int(1L),
      @driver.SqlValue::Int(max_i64),
      @driver.SqlValue::Float(3.141592653589793),
      @driver.SqlValue::Text(utf8_text),
      @driver.SqlValue::Bool(true),
      @driver.SqlValue::Bytes(bin_blob),
      @driver.SqlValue::Null,
    ],
  )
  assert_eq(r1.rows_affected, 1L)
  assert_eq(r1.last_insert_rowid, Some(1L))

  let _ = db.execute(
    "INSERT INTO items (id, big, flt, txt, flag, raw, opt) VALUES (?, ?, ?, ?, ?, ?, ?)",
    [
      @driver.SqlValue::Int(2L),
      @driver.SqlValue::Int(min_i64),
      @driver.SqlValue::Float(-0.5),
      @driver.SqlValue::Text(""),
      @driver.SqlValue::Bool(false),
      @driver.SqlValue::Bytes(empty_blob),
      @driver.SqlValue::Text("present"),
    ],
  )
  let _ = db.execute(
    "INSERT INTO items (id, big, flt, txt, flag, raw, opt) VALUES (?, ?, ?, ?, ?, ?, ?)",
    [
      @driver.SqlValue::Int(3L),
      @driver.SqlValue::Int(above_53),
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
    ],
  )
  let _ = db.execute(
    "INSERT INTO items (id, big, flt, txt, flag, raw, opt) VALUES (?, ?, ?, ?, ?, ?, ?)",
    [
      @driver.SqlValue::Int(4L),
      @driver.SqlValue::Int(below_53),
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
      @driver.SqlValue::Null,
    ],
  )

  let rows = db.query(
    "SELECT id, big, flt, txt, flag, raw, opt FROM items ORDER BY id ASC",
    [],
  )
  assert_eq(rows.length(), 4)
  assert_eq(rows[0].get("big"), Some(@driver.SqlValue::Int(max_i64)))
  assert_eq(
    rows[0].get("flt"),
    Some(@driver.SqlValue::Float(3.141592653589793)),
  )
  assert_eq(rows[0].get("txt"), Some(@driver.SqlValue::Text(utf8_text)))
  assert_eq(rows[0].get("flag"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(rows[0].get("raw"), Some(@driver.SqlValue::Bytes(bin_blob)))
  assert_eq(rows[0].get("opt"), Some(@driver.SqlValue::Null))

  assert_eq(rows[1].get("big"), Some(@driver.SqlValue::Int(min_i64)))
  assert_eq(rows[1].get("txt"), Some(@driver.SqlValue::Text("")))
  assert_eq(rows[1].get("flag"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(rows[1].get("raw"), Some(@driver.SqlValue::Bytes(empty_blob)))
  assert_eq(rows[1].get("opt"), Some(@driver.SqlValue::Text("present")))

  assert_eq(rows[2].get("big"), Some(@driver.SqlValue::Int(above_53)))
  assert_eq(rows[3].get("big"), Some(@driver.SqlValue::Int(below_53)))
  db.close()
}

///|
async test "sqlite driver classifies unique, not-null, foreign-key, and query errors consistently" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute(
    "CREATE TABLE parents (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE)",
    [],
  )
  let _ = db.execute(
    "CREATE TABLE children (id TEXT PRIMARY KEY, parent_id TEXT NOT NULL REFERENCES parents(id))",
    [],
  )
  let _ = db.execute("INSERT INTO parents (id, code) VALUES (?, ?)", [
    @driver.SqlValue::Text("p1"),
    @driver.SqlValue::Text("C-001"),
  ])

  let mut saw_unique = false
  try {
    let _ = db.execute("INSERT INTO parents (id, code) VALUES (?, ?)", [
      @driver.SqlValue::Text("p2"),
      @driver.SqlValue::Text("C-001"),
    ])
  } catch {
    @driver.DriverError::UniqueViolation(..) => saw_unique = true
    _ => ()
  }
  assert_true(saw_unique)

  let mut saw_not_null = false
  try {
    let _ = db.execute("INSERT INTO parents (id, code) VALUES (?, ?)", [
      @driver.SqlValue::Text("p3"),
      @driver.SqlValue::Null,
    ])
  } catch {
    @driver.DriverError::NotNullViolation(..) => saw_not_null = true
    _ => ()
  }
  assert_true(saw_not_null)

  let mut saw_fk = false
  try {
    let _ = db.execute("INSERT INTO children (id, parent_id) VALUES (?, ?)", [
      @driver.SqlValue::Text("c1"),
      @driver.SqlValue::Text("missing_parent"),
    ])
  } catch {
    @driver.DriverError::ForeignKeyViolation(..) => saw_fk = true
    _ => ()
  }
  assert_true(saw_fk)

  let mut saw_query_err = false
  try {
    let _ = db.query("SELECT * FROM non_existent_table", [])
  } catch {
    @driver.DriverError::QueryFailed(..) => saw_query_err = true
    _ => ()
  }
  assert_true(saw_query_err)
  db.close()
}

///|
async test "sqlite driver transactions, with_transaction rollback, and nested SAVEPOINT partial rollback" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute(
    "CREATE TABLE accounts (id TEXT PRIMARY KEY, balance INTEGER NOT NULL)",
    [],
  )

  // 1. Committed transaction via with_transaction
  let inserted : Int32 = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
    tx,
  ) {
    let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
      @driver.SqlValue::Text("a1"),
      @driver.SqlValue::Int(100L),
    ])
    1
  })
  assert_eq(inserted, 1)

  // 2. Rolled back transaction on callback error; original error re-raised
  let mut caught_boom = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
      tx,
    ) {
      let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
        @driver.SqlValue::Text("a2"),
        @driver.SqlValue::Int(200L),
      ])
      raise TestSentinelError::Boom("abort tx")
    })
  } catch {
    TestSentinelError::Boom(msg) => caught_boom = msg == "abort tx"
    _ => ()
  }
  assert_true(caught_boom)

  let after_rollback = db.query(
    "SELECT id, balance FROM accounts ORDER BY id",
    [],
  )
  assert_eq(after_rollback.length(), 1)
  assert_eq(after_rollback[0].get("id"), Some(@driver.SqlValue::Text("a1")))

  // 3. SAVEPOINT / ROLLBACK TO SAVEPOINT / RELEASE SAVEPOINT partial rollback
  let _ : Unit = @driver.with_transaction(
    @kernel.Cap::mint(),
    db,
    isolation=@driver.IsolationLevel::Serializable,
    async fn(tx) {
      let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
        @driver.SqlValue::Text("a3"),
        @driver.SqlValue::Int(300L),
      ])
      tx.savepoint("sp_outer")
      let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
        @driver.SqlValue::Text("a4_discarded"),
        @driver.SqlValue::Int(400L),
      ])
      tx.savepoint("sp_inner")
      let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
        @driver.SqlValue::Text("a5_discarded"),
        @driver.SqlValue::Int(500L),
      ])
      tx.rollback_to_savepoint("sp_outer")
      tx.release_savepoint("sp_outer")
      // Insert after savepoint rollback should persist
      let _ = tx.execute("INSERT INTO accounts (id, balance) VALUES (?, ?)", [
        @driver.SqlValue::Text("a6_kept"),
        @driver.SqlValue::Int(600L),
      ])
    },
  )

  let final_rows = db.query("SELECT id, balance FROM accounts ORDER BY id", [])
  assert_eq(final_rows.length(), 3)
  assert_eq(final_rows[0].get("id"), Some(@driver.SqlValue::Text("a1")))
  assert_eq(final_rows[1].get("id"), Some(@driver.SqlValue::Text("a3")))
  assert_eq(final_rows[2].get("id"), Some(@driver.SqlValue::Text("a6_kept")))

  // 4. Nested begin_transaction waits for its own transaction, and is given up
  let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let mut saw_nested_err = false
  try {
    let _ = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  } catch {
    @driver.DriverError::ConnectionBusy(_) => saw_nested_err = true
    _ => ()
  }
  assert_true(saw_nested_err)
  db.rollback(tx)

  // 5. Post-close operations return Closed
  db.close()
  let mut saw_closed = false
  try {
    let _ = db.query("SELECT 1", [])
  } catch {
    @driver.DriverError::Closed => saw_closed = true
    _ => ()
  }
  assert_true(saw_closed)
}

///|
test "dialect helpers and sqlite capability error contract" {
  assert_eq(@driver.Dialect::Sqlite.quote_identifier("users"), "\"users\"")
  assert_eq(@driver.Dialect::Sqlite.quote_identifier("a\"b"), "\"a\"\"b\"")
  assert_eq(@driver.Dialect::Sqlite.placeholder(1), "?")
  assert_eq(@driver.Dialect::Postgres.placeholder(3), "$3")
  assert_true(
    @driver.DriverCapability::postgres().supports_concurrent_connections,
  )

  let mut saw_capability_err = false
  @driver.DriverCapability::sqlite().check_for_update() catch {
    @driver.DriverError::TransactionCapability(_) => saw_capability_err = true
    _ => ()
  }
  assert_true(saw_capability_err)
}

///|
async test "sqlite driver handles primary key conflict, invalid open path, invalid savepoint, and accessors" {
  // Invalid path returns ConnectionFailed
  let mut saw_conn_err = false
  try {
    let _ = @driver.SqliteDriver::open(
      "/nonexistent_axiom_dir_99999/sub/test.db",
    )
  } catch {
    @driver.DriverError::ConnectionFailed(_) => saw_conn_err = true
    _ => ()
  }
  assert_true(saw_conn_err)

  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute(
    "CREATE TABLE pk_test (id TEXT PRIMARY KEY, val INTEGER)",
    [],
  )
  let _ = db.execute("INSERT INTO pk_test (id, val) VALUES (?, ?)", [
    @driver.SqlValue::Text("k1"),
    @driver.SqlValue::Int(42L),
  ])
  let mut saw_pk_unique = false
  try {
    let _ = db.execute("INSERT INTO pk_test (id, val) VALUES (?, ?)", [
      @driver.SqlValue::Text("k1"),
      @driver.SqlValue::Int(43L),
    ])
  } catch {
    @driver.DriverError::UniqueViolation(..) => saw_pk_unique = true
    _ => ()
  }
  assert_true(saw_pk_unique)

  // Invalid savepoint name rejected before reaching SQLite
  let mut saw_bad_sp = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
      tx,
    ) {
      tx.savepoint("bad; DROP TABLE pk_test")
    })
  } catch {
    @driver.DriverError::QueryFailed(..) => saw_bad_sp = true
    _ => ()
  }
  assert_true(saw_bad_sp)

  let rows = db.query("SELECT id, val FROM pk_test", [])
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].len(), 2)
  assert_eq(rows[0].get_at(0).bind(fn(v) { v.as_text() }), Some("k1"))
  assert_eq(rows[0].get_at(1).bind(fn(v) { v.as_int() }), Some(42L))
  assert_eq(rows[0].get_at(99), None)
  assert_true(@driver.SqlValue::Null.is_null())
  assert_eq(@driver.SqlValue::Bool(true).as_bool(), Some(true))
  assert_eq(@driver.SqlValue::Int(1L).as_bool(), Some(true))
  assert_eq(@driver.SqlValue::Int(0L).as_bool(), Some(false))
  assert_eq(@driver.SqlValue::Float(1.5).as_float(), Some(1.5))
  let b = Bytes::from_array([b'\xab'])
  assert_eq(@driver.SqlValue::Bytes(b).as_bytes(), Some(b))

  // Extra 32-bit/signed Int64 edge boundaries across native & JS
  let edges : Array[Int64] = [
    -1L, 0L, 1L, 2147483647L, -2147483648L, 4294967295L, 4294967296L,
  ]
  for v in edges {
    let r = db.query("SELECT ? AS v", [@driver.SqlValue::Int(v)])
    assert_eq(r[0].get("v"), Some(@driver.SqlValue::Int(v)))
  }

  // Stale transaction handle rejected even when a newer transaction is active
  let tx1 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  db.commit(tx1)
  let tx2 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let mut saw_stale_tx = false
  try {
    let _ = tx1.query("SELECT 1", [])
  } catch {
    @driver.DriverError::TransactionCapability(_) => saw_stale_tx = true
    _ => ()
  }
  assert_true(saw_stale_tx)
  db.rollback(tx2)
  db.close()
}

///|
async test "SQLite enables case_sensitive_like by default and get_env reads environment variables" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let rows_upper = db.query("SELECT ('Abc' LIKE 'A%') AS m", [])
  let rows_lower = db.query("SELECT ('Abc' LIKE 'a%') AS m", [])
  assert_eq(rows_upper[0].get("m"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(rows_lower[0].get("m"), Some(@driver.SqlValue::Int(0L)))
  db.close()

  // get_env returns Some for PATH and None for an unset variable
  assert_true(@driver.get_env("PATH") is Some(_))
  assert_eq(@driver.get_env("AXIOM_DEFINITELY_UNSET_ENV_VAR_Q03"), None)
}
