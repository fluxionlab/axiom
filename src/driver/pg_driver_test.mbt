///|
priv suberror PgTestSentinelError {
  Abort(String)
}

///|
async test "postgres driver open, pool lifecycle, broken conn recovery, foreign tx rejection, and full SqlValue roundtrip" {
  // Invalid max_connections rejected
  let mut saw_bad_pool = false
  try {
    let base = @driver.test_pg_base_url()
    let _ = @driver.PostgresDriver::open(base, max_connections=0)
  } catch {
    @driver.DriverError::ConnectionFailed(_) => saw_bad_pool = true
    _ => ()
  }
  assert_true(saw_bad_pool)

  // Unreachable port fails fast with ConnectionFailed
  let mut saw_conn_err = false
  try {
    let _ = @driver.PostgresDriver::open(
      "postgresql://axiom:axiom@127.0.0.1:1/axiom_default",
      max_connections=1,
    )
  } catch {
    @driver.DriverError::ConnectionFailed(_) => saw_conn_err = true
    _ => ()
  }
  assert_true(saw_conn_err)

  let _ : Unit = @driver.with_isolated_pg_db("c1_d1", max_connections=2, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    assert_eq(db.dialect(), @driver.Dialect::Postgres)
    assert_eq(db.capabilities(), @driver.DriverCapability::postgres())
    assert_eq(pg.max_connections(), 2)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)

    let _ = db.execute(
      "CREATE TABLE items (id BIGINT PRIMARY KEY, big BIGINT, flt DOUBLE PRECISION, txt TEXT, flag BOOLEAN, raw BYTEA, meta JSONB, opt TEXT)",
      [],
    )

    let max_i64 = 9223372036854775807L
    let min_i64 = -9223372036854775808L
    let above_53 = 9007199254740993L
    let below_53 = -9007199254740993L
    let empty_blob = Bytes::from_array([])
    let bin_blob = Bytes::from_array([
      b'\x00', b'\x01', b'\x7f', b'\x80', b'\xff',
    ])
    let utf8_text = "Axiom 事务引擎 🚀 — '; DROP TABLE items; --"

    let r1 = db.execute(
      "INSERT INTO items (id, big, flt, txt, flag, raw, meta, opt) VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8)",
      [
        @driver.SqlValue::Int(1L),
        @driver.SqlValue::Int(max_i64),
        @driver.SqlValue::Float(3.141592653589793),
        @driver.SqlValue::Text(utf8_text),
        @driver.SqlValue::Bool(true),
        @driver.SqlValue::Bytes(bin_blob),
        @driver.SqlValue::Text("{\"k\":\"v\",\"n\":1}"),
        @driver.SqlValue::Null,
      ],
    )
    assert_eq(r1.rows_affected, 1L)
    assert_eq(r1.last_insert_rowid, None)

    let _ = db.execute(
      "INSERT INTO items (id, big, flt, txt, flag, raw, meta, opt) VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8)",
      [
        @driver.SqlValue::Int(2L),
        @driver.SqlValue::Int(min_i64),
        @driver.SqlValue::Float(-0.5),
        @driver.SqlValue::Text(""),
        @driver.SqlValue::Bool(false),
        @driver.SqlValue::Bytes(empty_blob),
        @driver.SqlValue::Null,
        @driver.SqlValue::Text("present"),
      ],
    )
    let _ = db.execute(
      "INSERT INTO items (id, big, flt, txt, flag, raw, meta, opt) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
      [
        @driver.SqlValue::Int(3L),
        @driver.SqlValue::Int(above_53),
        @driver.SqlValue::Float(0.0),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ],
    )
    let _ = db.execute(
      "INSERT INTO items (id, big, flt, txt, flag, raw, meta, opt) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
      [
        @driver.SqlValue::Int(4L),
        @driver.SqlValue::Int(below_53),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ],
    )

    let rows = db.query(
      "SELECT id, big, flt, txt, flag, raw, meta, opt FROM items ORDER BY id ASC",
      [],
    )
    assert_eq(rows.length(), 4)
    assert_eq(rows[0].get("big"), Some(@driver.SqlValue::Int(max_i64)))
    assert_eq(
      rows[0].get("flt"),
      Some(@driver.SqlValue::Float(3.141592653589793)),
    )
    assert_eq(rows[0].get("txt"), Some(@driver.SqlValue::Text(utf8_text)))
    assert_eq(rows[0].get("flag"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[0].get("raw"), Some(@driver.SqlValue::Bytes(bin_blob)))
    assert_eq(
      rows[0].get("meta"),
      Some(@driver.SqlValue::Text("{\"k\": \"v\", \"n\": 1}")),
    )
    assert_eq(rows[0].get("opt"), Some(@driver.SqlValue::Null))

    assert_eq(rows[1].get("big"), Some(@driver.SqlValue::Int(min_i64)))
    assert_eq(rows[1].get("flt"), Some(@driver.SqlValue::Float(-0.5)))
    assert_eq(rows[1].get("txt"), Some(@driver.SqlValue::Text("")))
    assert_eq(rows[1].get("flag"), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[1].get("raw"), Some(@driver.SqlValue::Bytes(empty_blob)))
    assert_eq(rows[1].get("opt"), Some(@driver.SqlValue::Text("present")))

    assert_eq(rows[2].get("big"), Some(@driver.SqlValue::Int(above_53)))
    assert_eq(rows[2].get("flt"), Some(@driver.SqlValue::Float(0.0)))
    assert_eq(rows[3].get("big"), Some(@driver.SqlValue::Int(below_53)))

    // Extra 32-bit/signed Int64 edge boundaries
    let edges : Array[Int64] = [
      -1L, 0L, 1L, 2147483647L, -2147483648L, 4294967295L, 4294967296L,
    ]
    for v in edges {
      let r = db.query("SELECT $1::bigint AS v", [@driver.SqlValue::Int(v)])
      assert_eq(r[0].get("v"), Some(@driver.SqlValue::Int(v)))
    }

    // Pool waiting under contention (4 concurrent tasks on max_connections=2)
    let _ = db.execute("CREATE TABLE pool_hits (id BIGINT PRIMARY KEY)", [])
    @async.with_task_group(fn(group) {
      for idx = 1; idx <= 4; idx = idx + 1 {
        let row_id = idx.to_int64()
        group.spawn_bg(async fn() {
          let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
            tx,
          ) {
            let _ = tx.query("SELECT pg_sleep(0.02)", [])
            let _ = tx.execute("INSERT INTO pool_hits (id) VALUES ($1)", [
              @driver.SqlValue::Int(row_id),
            ])
          })
        })
      }
    })
    let hit_rows = db.query("SELECT count(*) AS cnt FROM pool_hits", [])
    assert_eq(hit_rows[0].get("cnt"), Some(@driver.SqlValue::Int(4L)))
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)

    // Callback rollback cleans up pool and re-raises original error
    let mut caught_abort = false
    try {
      let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
        tx,
      ) {
        let _ = tx.execute("INSERT INTO pool_hits (id) VALUES ($1)", [
          @driver.SqlValue::Int(999L),
        ])
        raise PgTestSentinelError::Abort("rollback_me")
      })
    } catch {
      PgTestSentinelError::Abort(m) => caught_abort = m == "rollback_me"
      _ => ()
    }
    assert_true(caught_abort)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
    let after_rb = db.query(
      "SELECT count(*) AS cnt FROM pool_hits WHERE id = 999",
      [],
    )
    assert_eq(after_rb[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

    // Broken connection recovery: terminate backend inside tx, pool discards broken conn without leak
    let broken_tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let mut saw_term_err = false
    try {
      let _ = broken_tx.query("SELECT pg_terminate_backend(pg_backend_pid())", [])
    } catch {
      _ => saw_term_err = true
    }
    assert_true(saw_term_err)
    db.rollback(broken_tx) catch {
      _ => ()
    }
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
    let recovered = db.query("SELECT 42::bigint AS ok", [])
    assert_eq(recovered[0].get("ok"), Some(@driver.SqlValue::Int(42L)))

    // Foreign tx_id & stale tx_id rejection across two independent PostgresDriver instances
    let pg2 = @driver.PostgresDriver::open(pg.url(), max_connections=2)
    let db2 : &@driver.DatabaseDriver = pg2
    let tx_a = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let tx_b = db2.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    assert_true(tx_a.tx_id() != tx_b.tx_id())

    let mut foreign_commit_rejected = false
    db.commit(tx_b) catch {
      @driver.DriverError::TransactionCapability(_) =>
        foreign_commit_rejected = true
      _ => ()
    }
    assert_true(foreign_commit_rejected)

    let mut foreign_rb_rejected = false
    db.rollback(tx_b) catch {
      @driver.DriverError::TransactionCapability(_) =>
        foreign_rb_rejected = true
      _ => ()
    }
    assert_true(foreign_rb_rejected)

    db.commit(tx_a)
    db2.rollback(tx_b)

    // Stale tx handle rejected on query, commit, and rollback
    let mut stale_query_rejected = false
    try {
      let _ = tx_a.query("SELECT 1", [])
    } catch {
      @driver.DriverError::TransactionCapability(_) =>
        stale_query_rejected = true
      _ => ()
    }
    assert_true(stale_query_rejected)

    let mut stale_commit_rejected = false
    db.commit(tx_a) catch {
      @driver.DriverError::TransactionCapability(_) =>
        stale_commit_rejected = true
      _ => ()
    }
    assert_true(stale_commit_rejected)

    // Post-close operations return Closed and close() is idempotent
    db2.close()
    db2.close()
    let mut saw_closed = false
    try {
      let _ = db2.query("SELECT 1", [])
    } catch {
      @driver.DriverError::Closed => saw_closed = true
      _ => ()
    }
    assert_true(saw_closed)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}

///|
async test "postgres SQLSTATE exact classification (40001, 40P01, 55P03, 23505+constraint, 23502+column, 23503)" {
  let _ : Unit = @driver.with_isolated_pg_db("c1_d2", max_connections=4, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute(
      "CREATE TABLE parents (id TEXT PRIMARY KEY, code TEXT NOT NULL, CONSTRAINT uq_d2_code UNIQUE (code))",
      [],
    )
    let _ = db.execute(
      "CREATE TABLE children (id TEXT PRIMARY KEY, parent_id TEXT NOT NULL REFERENCES parents(id))",
      [],
    )
    let _ = db.execute("INSERT INTO parents (id, code) VALUES ($1, $2)", [
      @driver.SqlValue::Text("p1"),
      @driver.SqlValue::Text("C-001"),
    ])

    // 23505 -> UniqueViolation with exact constraint name
    let mut unique_constraint : String? = None
    try {
      let _ = db.execute("INSERT INTO parents (id, code) VALUES ($1, $2)", [
        @driver.SqlValue::Text("p2"),
        @driver.SqlValue::Text("C-001"),
      ])
    } catch {
      @driver.DriverError::UniqueViolation(constraint~, ..) =>
        unique_constraint = constraint
      _ => ()
    }
    assert_eq(unique_constraint, Some("uq_d2_code"))

    // 23502 -> NotNullViolation with exact column name
    let mut nn_column : String? = None
    try {
      let _ = db.execute("INSERT INTO parents (id, code) VALUES ($1, $2)", [
        @driver.SqlValue::Text("p3"),
        @driver.SqlValue::Null,
      ])
    } catch {
      @driver.DriverError::NotNullViolation(column~, ..) => nn_column = column
      _ => ()
    }
    assert_eq(nn_column, Some("code"))

    // 23503 -> ForeignKeyViolation
    let mut saw_fk = false
    try {
      let _ = db.execute(
        "INSERT INTO children (id, parent_id) VALUES ($1, $2)",
        [@driver.SqlValue::Text("c1"), @driver.SqlValue::Text("missing")],
      )
    } catch {
      @driver.DriverError::ForeignKeyViolation(..) => saw_fk = true
      _ => ()
    }
    assert_true(saw_fk)

    // 42P01 -> QueryFailed with sqlstate
    let mut qf_code : String? = None
    try {
      let _ = db.query("SELECT * FROM nonexistent_d2_table", [])
    } catch {
      @driver.DriverError::QueryFailed(sqlstate~, ..) => qf_code = sqlstate
      _ => ()
    }
    assert_eq(qf_code, Some("42P01"))

    // 40001 via real PostgreSQL error path
    let mut ser_code : String? = None
    try {
      let _ = db.execute(
        "DO $$ BEGIN RAISE EXCEPTION 'ser_fail' USING ERRCODE = '40001'; END $$;",
        [],
      )
    } catch {
      @driver.DriverError::RetryableConflict(sqlstate~, ..) =>
        ser_code = sqlstate
      _ => ()
    }
    assert_eq(ser_code, Some("40001"))

    // 55P03 (lock_not_available) via real FOR UPDATE NOWAIT
    let _ = db.execute("CREATE TABLE locks (id INT PRIMARY KEY, v INT)", [])
    let _ = db.execute("INSERT INTO locks (id, v) VALUES (1, 0), (2, 0)", [])
    let tx_hold = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = tx_hold.query("SELECT id FROM locks WHERE id = 1 FOR UPDATE", [])
    let mut lock_code : String? = None
    try {
      let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
        tx2,
      ) {
        let _ = tx2.query(
          "SELECT id FROM locks WHERE id = 1 FOR UPDATE NOWAIT",
          [],
        )
      })
    } catch {
      @driver.DriverError::RetryableConflict(sqlstate~, ..) =>
        lock_code = sqlstate
      _ => ()
    }
    db.rollback(tx_hold)
    assert_eq(lock_code, Some("55P03"))

    // 40P01 (deadlock_detected) via real two-connection lock cycle
    let mut a_locked_1 = false
    let mut b_locked_2 = false
    let mut deadlock_hits = 0
    let mut commit_hits = 0
    @async.with_timeout(5000, async fn() {
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          try {
            let _ = tx.execute("SET LOCAL deadlock_timeout = '20ms'", [])
            let _ = tx.query("SELECT id FROM locks WHERE id = 1 FOR UPDATE", [])
            a_locked_1 = true
            while !b_locked_2 {
              @async.sleep(2)
            }
            let _ = tx.query("SELECT id FROM locks WHERE id = 2 FOR UPDATE", [])
            db.commit(tx)
            commit_hits = commit_hits + 1
          } catch {
            @driver.DriverError::RetryableConflict(sqlstate=Some("40P01"), ..) => {
              deadlock_hits = deadlock_hits + 1
              db.rollback(tx) catch {
                _ => ()
              }
            }
            err => {
              db.rollback(tx) catch {
                _ => ()
              }
              raise err
            }
          }
        })
        group.spawn_bg(async fn() {
          let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          try {
            let _ = tx.execute("SET LOCAL deadlock_timeout = '20ms'", [])
            let _ = tx.query("SELECT id FROM locks WHERE id = 2 FOR UPDATE", [])
            b_locked_2 = true
            while !a_locked_1 {
              @async.sleep(2)
            }
            let _ = tx.query("SELECT id FROM locks WHERE id = 1 FOR UPDATE", [])
            db.commit(tx)
            commit_hits = commit_hits + 1
          } catch {
            @driver.DriverError::RetryableConflict(sqlstate=Some("40P01"), ..) => {
              deadlock_hits = deadlock_hits + 1
              db.rollback(tx) catch {
                _ => ()
              }
            }
            err => {
              db.rollback(tx) catch {
                _ => ()
              }
              raise err
            }
          }
        })
      })
    })
    assert_eq(deadlock_hits, 1)
    assert_eq(commit_hits, 1)
    assert_eq(pg.active_tx_count(), 0)
  })
}

///|
async test "DriverCapability and TransactionCapability enforcement across SQLite and PostgreSQL" {
  let sqlite_cap = @driver.DriverCapability::sqlite()
  assert_true(sqlite_cap.supports_transactions)
  assert_true(sqlite_cap.supports_savepoints)
  assert_true(sqlite_cap.supports_serializable)
  assert_true(sqlite_cap.supports_returning)
  assert_false(sqlite_cap.supports_concurrent_connections)
  assert_true(sqlite_cap.supports_on_conflict_do_nothing)
  assert_false(sqlite_cap.supports_for_update)

  let pg_cap = @driver.DriverCapability::postgres()
  assert_true(pg_cap.supports_transactions)
  assert_true(pg_cap.supports_savepoints)
  assert_true(pg_cap.supports_serializable)
  assert_true(pg_cap.supports_returning)
  assert_true(pg_cap.supports_concurrent_connections)
  assert_true(pg_cap.supports_on_conflict_do_nothing)
  assert_true(pg_cap.supports_for_update)

  // check_isolation & check_for_update & check_savepoints
  sqlite_cap.check_isolation(@driver.IsolationLevel::ReadCommitted)
  sqlite_cap.check_isolation(@driver.IsolationLevel::Serializable)
  sqlite_cap.check_savepoints()
  let mut sqlite_for_update_err = false
  sqlite_cap.check_for_update() catch {
    @driver.DriverError::TransactionCapability(_) =>
      sqlite_for_update_err = true
    _ => ()
  }
  assert_true(sqlite_for_update_err)

  pg_cap.check_isolation(@driver.IsolationLevel::ReadCommitted)
  pg_cap.check_isolation(@driver.IsolationLevel::Serializable)
  pg_cap.check_savepoints()
  pg_cap.check_for_update()

  let no_tx_cap : @driver.DriverCapability = {
    ..sqlite_cap,
    supports_transactions: false,
    supports_savepoints: false,
  }
  let mut no_tx_rc_err = false
  no_tx_cap.check_isolation(@driver.IsolationLevel::ReadCommitted) catch {
    @driver.DriverError::TransactionCapability(_) => no_tx_rc_err = true
    _ => ()
  }
  assert_true(no_tx_rc_err)

  let mut no_sp_err = false
  no_tx_cap.check_savepoints() catch {
    @driver.DriverError::TransactionCapability(_) => no_sp_err = true
    _ => ()
  }
  assert_true(no_sp_err)

  let no_ser_cap : @driver.DriverCapability = {
    ..pg_cap,
    supports_serializable: false,
  }
  no_ser_cap.check_isolation(@driver.IsolationLevel::ReadCommitted)
  let mut no_ser_err = false
  no_ser_cap.check_isolation(@driver.IsolationLevel::Serializable) catch {
    @driver.DriverError::TransactionCapability(_) => no_ser_err = true
    _ => ()
  }
  assert_true(no_ser_err)

  // SQLite live driver capability and cross-instance foreign tx rejection
  let s1 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let s2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(s1.capabilities(), sqlite_cap)
  let tx1 = s1.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let tx2 = s2.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  assert_true(tx1.tx_id() != tx2.tx_id())
  let mut sqlite_foreign_err = false
  s1.commit(tx2) catch {
    @driver.DriverError::TransactionCapability(_) => sqlite_foreign_err = true
    _ => ()
  }
  assert_true(sqlite_foreign_err)
  s1.rollback(tx1)
  s2.rollback(tx2)
  s1.close()
  s2.close()

  // Live PostgresDriver reports postgres capabilities and runs queries
  let _ : Unit = @driver.with_isolated_pg_db("c1_d3", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    assert_eq(db.capabilities(), pg_cap)
    let r = db.query("SELECT 1::bigint AS one", [])
    assert_eq(r[0].get("one"), Some(@driver.SqlValue::Int(1L)))
  })

  // Live PostgresDriver::open rejects invalid pool configuration with typed ConnectionFailed
  let mut invalid_open_failed = false
  try {
    let _ = @driver.PostgresDriver::open(
      "postgresql://axiom:axiom@127.0.0.1:55439/axiom_default",
      max_connections=0,
    )
  } catch {
    @driver.DriverError::ConnectionFailed(_) => invalid_open_failed = true
    _ => ()
  }
  assert_true(invalid_open_failed)
}

///|
async test "single-process multi-task non-blocking PG lock wait (ON CONFLICT DO NOTHING) and savepoints without deadlock" {
  let _ : Unit = @driver.with_isolated_pg_db("c1_d4", max_connections=4, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute(
      "CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)",
      [],
    )

    // 1. Commit path: tx2 blocks in PG on k1 until tx1 commits, then sees rows_affected == 0
    let mut t1_inserted = false
    let mut t2_rows_affected = -1L
    let mut t2_observed = ""
    @async.with_timeout(5000, async fn() {
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
            tx1,
          ) {
            let r = tx1.execute(
              "INSERT INTO kv (k, v) VALUES ($1, $2) ON CONFLICT (k) DO NOTHING",
              [@driver.SqlValue::Text("k1"), @driver.SqlValue::Text("winner")],
            )
            assert_eq(r.rows_affected, 1L)
            t1_inserted = true
            @async.sleep(50)
          })
        })
        group.spawn_bg(async fn() {
          while !t1_inserted {
            @async.sleep(2)
          }
          let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
            tx2,
          ) {
            let r = tx2.execute(
              "INSERT INTO kv (k, v) VALUES ($1, $2) ON CONFLICT (k) DO NOTHING",
              [@driver.SqlValue::Text("k1"), @driver.SqlValue::Text("loser")],
            )
            t2_rows_affected = r.rows_affected
            let sel = tx2.query("SELECT v FROM kv WHERE k = $1", [
              @driver.SqlValue::Text("k1"),
            ])
            t2_observed = sel[0]
              .get("v")
              .bind(fn(v) { v.as_text() })
              .unwrap_or("")
          })
        })
      })
    })
    assert_eq(t2_rows_affected, 0L)
    assert_eq(t2_observed, "winner")

    // 2. Rollback path: tx1 rolls back k2 after holding lock; tx2 unblocks with rows_affected == 1
    let mut t1_inserted_k2 = false
    let mut t2_k2_rows = -1L
    @async.with_timeout(5000, async fn() {
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
              tx1,
            ) {
              let r = tx1.execute(
                "INSERT INTO kv (k, v) VALUES ($1, $2) ON CONFLICT (k) DO NOTHING",
                [
                  @driver.SqlValue::Text("k2"),
                  @driver.SqlValue::Text("rolled_back"),
                ],
              )
              assert_eq(r.rows_affected, 1L)
              t1_inserted_k2 = true
              @async.sleep(50)
              raise PgTestSentinelError::Abort("release_k2")
            })
          } catch {
            PgTestSentinelError::Abort(_) => ()
            err => raise err
          }
        })
        group.spawn_bg(async fn() {
          while !t1_inserted_k2 {
            @async.sleep(2)
          }
          let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
            tx2,
          ) {
            let r = tx2.execute(
              "INSERT INTO kv (k, v) VALUES ($1, $2) ON CONFLICT (k) DO NOTHING",
              [
                @driver.SqlValue::Text("k2"),
                @driver.SqlValue::Text("second_wins"),
              ],
            )
            t2_k2_rows = r.rows_affected
          })
        })
      })
    })
    assert_eq(t2_k2_rows, 1L)
    let k2_rows = db.query("SELECT v FROM kv WHERE k = $1", [
      @driver.SqlValue::Text("k2"),
    ])
    assert_eq(k2_rows[0].get("v"), Some(@driver.SqlValue::Text("second_wins")))

    // 3. SAVEPOINT / ROLLBACK TO SAVEPOINT / RELEASE SAVEPOINT on PostgreSQL
    // including recovery from a 23505 error (25P02 aborted subtransaction)
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
      tx,
    ) {
      let _ = tx.execute("INSERT INTO kv (k, v) VALUES ($1, $2)", [
        @driver.SqlValue::Text("sp_keep_1"),
        @driver.SqlValue::Text("v1"),
      ])
      tx.savepoint("sp_outer")
      let _ = tx.execute("INSERT INTO kv (k, v) VALUES ($1, $2)", [
        @driver.SqlValue::Text("sp_drop"),
        @driver.SqlValue::Text("v2"),
      ])
      // Trigger a real 23505 unique conflict inside the savepoint
      let mut saw_inner_23505 = false
      try {
        let _ = tx.execute("INSERT INTO kv (k, v) VALUES ($1, $2)", [
          @driver.SqlValue::Text("sp_keep_1"),
          @driver.SqlValue::Text("dup"),
        ])
      } catch {
        @driver.DriverError::UniqueViolation(..) => saw_inner_23505 = true
        _ => ()
      }
      assert_true(saw_inner_23505)
      // ROLLBACK TO SAVEPOINT clears the aborted subtransaction state
      tx.rollback_to_savepoint("sp_outer")
      tx.release_savepoint("sp_outer")
      let _ = tx.execute("INSERT INTO kv (k, v) VALUES ($1, $2)", [
        @driver.SqlValue::Text("sp_keep_2"),
        @driver.SqlValue::Text("v3"),
      ])
    })
    let sp_rows = db.query(
      "SELECT k FROM kv WHERE k LIKE 'sp_%' ORDER BY k ASC",
      [],
    )
    assert_eq(sp_rows.length(), 2)
    assert_eq(sp_rows[0].get("k"), Some(@driver.SqlValue::Text("sp_keep_1")))
    assert_eq(sp_rows[1].get("k"), Some(@driver.SqlValue::Text("sp_keep_2")))

    // Invalid savepoint identifier rejected
    let mut bad_sp_rejected = false
    try {
      let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
        tx,
      ) {
        tx.savepoint("bad; DROP TABLE kv")
      })
    } catch {
      @driver.DriverError::QueryFailed(..) => bad_sp_rejected = true
      _ => ()
    }
    assert_true(bad_sp_rejected)
    assert_eq(pg.active_tx_count(), 0)
  })
}

///|
async test "real PostgreSQL SERIALIZABLE write-skew 40001 detection and transaction-bound connection isolation" {
  let _ : Unit = @driver.with_isolated_pg_db("c1_d5", max_connections=4, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg

    // Part A: Transaction-bound connection isolation (uncommitted writes invisible to other connections)
    let _ = db.execute("CREATE TABLE iso_t (id TEXT PRIMARY KEY)", [])
    @async.with_timeout(3000, async fn() {
      let tx1 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      errdefer @async.protect_from_cancel(async fn() {
        db.rollback(tx1) catch {
          _ => ()
        }
      })
      let _ = tx1.execute("INSERT INTO iso_t (id) VALUES ($1)", [
        @driver.SqlValue::Text("hidden"),
      ])
      let tx1_own = tx1.query("SELECT count(*) AS cnt FROM iso_t", [])
      assert_eq(tx1_own[0].get("cnt"), Some(@driver.SqlValue::Int(1L)))

      let outer_before = db.query("SELECT count(*) AS cnt FROM iso_t", [])
      assert_eq(outer_before[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

      let tx2 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let tx2_before = tx2.query("SELECT count(*) AS cnt FROM iso_t", [])
      assert_eq(tx2_before[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))
      db.rollback(tx2)

      db.commit(tx1)
    })
    let outer_after = db.query("SELECT count(*) AS cnt FROM iso_t", [])
    assert_eq(outer_after[0].get("cnt"), Some(@driver.SqlValue::Int(1L)))

    // Part B: Real PostgreSQL SERIALIZABLE write-skew 40001 detection across 5 rounds
    let _ = db.execute(
      "CREATE TABLE on_call (id INT PRIMARY KEY, active BOOLEAN NOT NULL)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO on_call (id, active) VALUES (1, true), (2, true)",
      [],
    )

    for round = 0; round < 5; round = round + 1 {
      let _ = db.execute("UPDATE on_call SET active = true", [])
      let mut r1_read = false
      let mut r2_read = false
      let mut committed = 0
      let mut conflicts_40001 = 0

      @async.with_timeout(5000, async fn() {
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            try {
              let _ : Unit = @driver.with_transaction(
                @kernel.Cap::mint(),
                db,
                isolation=@driver.IsolationLevel::Serializable,
                async fn(tx) {
                  let rows = tx.query(
                    "SELECT count(*) AS cnt FROM on_call WHERE active = true",
                    [],
                  )
                  assert_eq(rows[0].get("cnt"), Some(@driver.SqlValue::Int(2L)))
                  r1_read = true
                  while !r2_read {
                    @async.sleep(1)
                  }
                  let _ = tx.execute(
                    "UPDATE on_call SET active = false WHERE id = 1",
                    [],
                  )
                },
              )
              committed = committed + 1
            } catch {
              @driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ..) =>
                conflicts_40001 = conflicts_40001 + 1
              err => raise err
            }
          })
          group.spawn_bg(async fn() {
            try {
              let _ : Unit = @driver.with_transaction(
                @kernel.Cap::mint(),
                db,
                isolation=@driver.IsolationLevel::Serializable,
                async fn(tx) {
                  let rows = tx.query(
                    "SELECT count(*) AS cnt FROM on_call WHERE active = true",
                    [],
                  )
                  assert_eq(rows[0].get("cnt"), Some(@driver.SqlValue::Int(2L)))
                  r2_read = true
                  while !r1_read {
                    @async.sleep(1)
                  }
                  let _ = tx.execute(
                    "UPDATE on_call SET active = false WHERE id = 2",
                    [],
                  )
                },
              )
              committed = committed + 1
            } catch {
              @driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ..) =>
                conflicts_40001 = conflicts_40001 + 1
              err => raise err
            }
          })
        })
      })

      assert_eq(committed, 1)
      assert_eq(conflicts_40001, 1)
      let active_left = db.query(
        "SELECT count(*) AS cnt FROM on_call WHERE active = true",
        [],
      )
      assert_eq(active_left[0].get("cnt"), Some(@driver.SqlValue::Int(1L)))
      assert_eq(pg.active_tx_count(), 0)
      assert_eq(pg.in_flight_count(), 0)
    }
  })
}

///|
async test "isolated axiom_test_<wt_hash>_<seq> database allocation, port 5432 guard, and DROP DATABASE WITH (FORCE) cleanup" {
  // Forbidden port 5432 & missing port & bad scheme rejected
  let forbidden_port_url = "postgresql://axiom:axiom@pg-host:" +
    "5432/axiom_default"
  let mut rejected_5432 = false
  @driver.validate_test_pg_url(forbidden_port_url) catch {
    @driver.DriverError::ConnectionFailed(_) => rejected_5432 = true
    _ => ()
  }
  assert_true(rejected_5432)

  let mut rejected_default_port = false
  @driver.validate_test_pg_url("postgresql://axiom:axiom@pg-host/axiom_default") catch {
    @driver.DriverError::ConnectionFailed(_) => rejected_default_port = true
    _ => ()
  }
  assert_true(rejected_default_port)

  let mut rejected_scheme = false
  @driver.validate_test_pg_url("mysql://axiom:axiom@127.0.0.1:55439/db") catch {
    @driver.DriverError::ConnectionFailed(_) => rejected_scheme = true
    _ => ()
  }
  assert_true(rejected_scheme)

  let base_url = @driver.test_pg_base_url()
  let wt_hash = @driver.test_pg_wt_hash()
  assert_eq(wt_hash.length(), 8)

  // Normal path: creates axiom_test_<wt_hash>_<tag>_..., forces drop even with secondary connection open
  let mut ok_db_name = ""
  let mut secondary_driver : @driver.PostgresDriver? = None
  let ret = @driver.with_isolated_pg_db("c1_d6_ok", async fn(pg) {
    ok_db_name = pg.database_name()
    assert_true(ok_db_name.has_prefix("axiom_test_" + wt_hash + "_c1_d6_ok_"))
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute("CREATE TABLE t (x INT)", [])
    let _ = db.execute("INSERT INTO t (x) VALUES (7)", [])
    let extra = @driver.PostgresDriver::open(pg.url(), max_connections=1)
    let extra_db : &@driver.DatabaseDriver = extra
    let check_rows = extra_db.query("SELECT x FROM t", [])
    assert_eq(check_rows[0].get("x"), Some(@driver.SqlValue::Int(7L)))
    // Intentionally hold secondary_driver open across callback return to verify DROP DATABASE ... WITH (FORCE)
    secondary_driver = Some(extra)
    "done_ok"
  })
  assert_eq(ret, "done_ok")
  match secondary_driver {
    Some(extra) => {
      let extra_db : &@driver.DatabaseDriver = extra
      extra_db.close()
    }
    None => ()
  }

  let admin = @driver.PostgresDriver::open(base_url, max_connections=1)
  let admin_db : &@driver.DatabaseDriver = admin
  let ok_left = admin_db.query(
    "SELECT count(*) AS cnt FROM pg_database WHERE datname = $1",
    [@driver.SqlValue::Text(ok_db_name)],
  )
  assert_eq(ok_left[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

  // Error path: callback error re-raised and isolated database still dropped
  let mut err_db_name = ""
  let mut saw_err = false
  try {
    let _ : Unit = @driver.with_isolated_pg_db("c1_d6_err", async fn(pg) {
      err_db_name = pg.database_name()
      assert_true(
        err_db_name.has_prefix("axiom_test_" + wt_hash + "_c1_d6_err_"),
      )
      let db : &@driver.DatabaseDriver = pg
      let _ = db.execute("CREATE TABLE err_cleanup (id INT)", [])
      raise PgTestSentinelError::Abort("boom_d6")
    })
  } catch {
    PgTestSentinelError::Abort(m) => saw_err = m == "boom_d6"
    _ => ()
  }
  assert_true(saw_err)
  let err_left = admin_db.query(
    "SELECT count(*) AS cnt FROM pg_database WHERE datname = $1",
    [@driver.SqlValue::Text(err_db_name)],
  )
  assert_eq(err_left[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))
  admin_db.close()
}

///|
async test "postgres high-concurrency pool contention (max_connections=2, 16 concurrent queries/txs + pg_sleep) and close wakes queued waiters" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "pool_cond_wake",
    max_connections=2,
    async fn(pg) {
      let db : &@driver.DatabaseDriver = pg
      let _ = db.execute(
        "CREATE TABLE pool_work (worker_id BIGINT PRIMARY KEY, val BIGINT NOT NULL)",
        [],
      )

      let results : Array[Int64] = Array::make(16, -1L)
      @async.with_task_group(fn(group) {
        for i = 0; i < 16; i = i + 1 {
          let worker_idx = i
          let worker_id = i.to_int64()
          group.spawn_bg(async fn() {
            if worker_idx % 2 == 0 {
              let rows = db.query(
                "SELECT pg_sleep(0.02), ($1::bigint * 10 + 7) AS out_val",
                [@driver.SqlValue::Int(worker_id)],
              )
              match rows.get(0) {
                Some(row) =>
                  match row.get("out_val") {
                    Some(@driver.SqlValue::Int(v)) => results[worker_idx] = v
                    _ => ()
                  }
                None => ()
              }
            } else {
              let computed = @driver.with_transaction(
                @kernel.Cap::mint(),
                db,
                isolation=@driver.IsolationLevel::ReadCommitted,
                async fn(tx) {
                  let _ = tx.query("SELECT pg_sleep(0.02)", [])
                  let val = worker_id * 10L + 7L
                  let _ = tx.execute(
                    "INSERT INTO pool_work (worker_id, val) VALUES ($1, $2)",
                    [
                      @driver.SqlValue::Int(worker_id),
                      @driver.SqlValue::Int(val),
                    ],
                  )
                  val
                },
              )
              results[worker_idx] = computed
            }
          })
        }
      })

      for i = 0; i < 16; i = i + 1 {
        assert_eq(results[i], i.to_int64() * 10L + 7L)
      }

      let persisted = db.query(
        "SELECT worker_id, val FROM pool_work ORDER BY worker_id ASC",
        [],
      )
      assert_eq(persisted.length(), 8)
      for idx = 0; idx < 8; idx = idx + 1 {
        let expected_id = (idx * 2 + 1).to_int64()
        assert_eq(
          persisted[idx].get("worker_id"),
          Some(@driver.SqlValue::Int(expected_id)),
        )
        assert_eq(
          persisted[idx].get("val"),
          Some(@driver.SqlValue::Int(expected_id * 10L + 7L)),
        )
      }
      assert_eq(pg.active_tx_count(), 0)
      assert_eq(pg.in_flight_count(), 0)

      // Verify closing a saturated pool immediately wakes all queued waiters with Closed.
      let saturated = @driver.PostgresDriver::open(pg.url(), max_connections=2)
      let sat_db : &@driver.DatabaseDriver = saturated
      let tx1 = sat_db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let tx2 = sat_db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let _ = tx1.query("SELECT 1", [])
      let _ = tx2.query("SELECT 1", [])
      assert_eq(saturated.active_tx_count(), 2)
      assert_eq(saturated.in_flight_count(), 2)

      let waiter_closed = Array::make(6, false)
      @async.with_task_group(async fn(group) {
        for w = 0; w < 6; w = w + 1 {
          let idx = w
          group.spawn_bg(async fn() {
            try {
              let _ = sat_db.query("SELECT 42", [])
            } catch {
              @driver.DriverError::Closed => waiter_closed[idx] = true
              _ => ()
            }
          })
        }
        // Give waiters a brief tick to park on the pool condition variable, then close.
        @async.sleep(20)
        sat_db.close()
      })

      for w = 0; w < 6; w = w + 1 {
        assert_true(waiter_closed[w])
      }
      assert_eq(saturated.active_tx_count(), 0)
      assert_eq(saturated.in_flight_count(), 0)
    },
  )
}
