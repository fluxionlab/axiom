///|
test "SqlValue arbitrary-precision BigInt decimal helpers handle values beyond Int64::MAX without exposing @core" {
  // 1.8e19 + 1 exceeds Int64::MAX (9_223_372_036_854_775_807).
  let wide : @bigint.BigInt = 18000000000000000001N
  let v = @driver.SqlValue::decimal_from_unscaled(wide, scale=4)
  assert_eq(v.as_decimal_unscaled(), Some((wide, 4)))

  let neg_high_scale : @bigint.BigInt = -123456789012345678N
  let v2 = @driver.SqlValue::decimal_from_unscaled(neg_high_scale, scale=17)
  assert_eq(v2.as_decimal_unscaled(), Some((neg_high_scale, 17)))

  assert_eq(@driver.SqlValue::Int(42L).as_decimal_unscaled(), None)
  assert_eq(@driver.SqlValue::Null.as_decimal_unscaled(), None)
}

///|
test "DriverError::classify maps connection loss, indeterminate commit, constraints, and 40001/40P01 retryables" {
  let conn_err = @driver.DriverError::ConnectionFailed("socket reset")
  assert_true(conn_err.lost_connection())
  assert_eq(conn_err.classify(), @driver.DriverFailureKind::ConnectionLost)
  assert_eq(
    conn_err.classify(during_commit=true),
    @driver.DriverFailureKind::IndeterminateCommit,
  )

  let fatal_08 = @driver.DriverError::QueryFailed(
    sqlstate=Some("08006"),
    message="connection failure",
  )
  assert_true(fatal_08.lost_connection())
  assert_eq(fatal_08.classify(), @driver.DriverFailureKind::ConnectionLost)
  assert_eq(
    fatal_08.classify(during_commit=true),
    @driver.DriverFailureKind::IndeterminateCommit,
  )

  let uq = @driver.DriverError::UniqueViolation(
    constraint=Some("uq_orders_code"),
    message="duplicate key",
  )
  assert_eq(
    uq.classify(),
    @driver.DriverFailureKind::ConstraintRefused(
      sqlstate=Some("23505"),
      constraint=Some("uq_orders_code"),
    ),
  )

  let chk = @driver.DriverError::CheckViolation(
    constraint=Some("chk_buyer_ne_seller"),
    message="check violation",
  )
  assert_eq(
    chk.classify(),
    @driver.DriverFailureKind::ConstraintRefused(
      sqlstate=Some("23514"),
      constraint=Some("chk_buyer_ne_seller"),
    ),
  )

  let fk = @driver.DriverError::ForeignKeyViolation(message="fk violation")
  assert_eq(
    fk.classify(constraint_hint=Some("fk_child_parent")),
    @driver.DriverFailureKind::ConstraintRefused(
      sqlstate=Some("23503"),
      constraint=Some("fk_child_parent"),
    ),
  )

  let retry_40001 = @driver.DriverError::RetryableConflict(
    sqlstate=Some("40001"),
    message="serialization failure",
  )
  let retry_40p01 = @driver.DriverError::RetryableConflict(
    sqlstate=Some("40P01"),
    message="deadlock detected",
  )
  assert_eq(
    retry_40001.classify(),
    @driver.DriverFailureKind::RetryableConflict,
  )
  assert_eq(
    retry_40p01.classify(),
    @driver.DriverFailureKind::RetryableConflict,
  )
  // Raw QueryFailed with 40001/40P01 also maps to RetryableConflict.
  assert_eq(
    @driver.DriverError::QueryFailed(
      sqlstate=Some("40001"),
      message="serialization",
    ).classify(),
    @driver.DriverFailureKind::RetryableConflict,
  )
  assert_eq(
    @driver.DriverError::QueryFailed(sqlstate=Some("40P01"), message="deadlock").classify(),
    @driver.DriverFailureKind::RetryableConflict,
  )
  assert_eq(
    @driver.DriverError::QueryFailed(
      sqlstate=Some("22012"),
      message="division by zero",
    ).classify(),
    @driver.DriverFailureKind::Other,
  )
}

///|
async test "postgres: TransactionConn::last_constraint_name captures PG_DIAG_CONSTRAINT_NAME including deferred 23503 FK and clears per statement" {
  @driver.with_isolated_pg_db("pg_constraint_slot", max_connections=2, async fn(
    pg,
  ) {
    let counting = @driver.CountingDriver::new(pg)
    let db : &@driver.DatabaseDriver = counting
    let _ = db.execute(
      "CREATE TABLE parents (id TEXT PRIMARY KEY, code TEXT NOT NULL CONSTRAINT uq_parent_code UNIQUE, amount BIGINT NOT NULL CONSTRAINT chk_parent_nonneg CHECK (amount >= 0))",
      [],
    )
    let _ = db.execute(
      "CREATE TABLE children (id TEXT PRIMARY KEY, parent_id TEXT NOT NULL, CONSTRAINT fk_child_parent_deferred FOREIGN KEY (parent_id) REFERENCES parents(id) DEFERRABLE INITIALLY DEFERRED)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO parents (id, code, amount) VALUES ('p1', 'C1', 100)",
      [],
    )

    // 1. Immediate UNIQUE (23505), CHECK (23514), and deferred FK via SET CONSTRAINTS ALL IMMEDIATE (23503)
    //    within a single transaction using savepoints, verifying diagnostic slot resets on every statement.
    let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    assert_eq(tx.last_constraint_name(), None)

    tx.savepoint("sp_uq")
    let uq_err = try {
      let _ = tx.execute(
        "INSERT INTO parents (id, code, amount) VALUES ('p2', 'C1', 10)",
        [],
      )
      None
    } catch {
      err => Some(err)
    }
    guard uq_err is Some(err) else { fail("expected 23505 unique violation") }
    assert_eq(tx.last_constraint_name(), Some("uq_parent_code"))
    assert_eq(
      err.classify(constraint_hint=tx.last_constraint_name()),
      @driver.DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23505"),
        constraint=Some("uq_parent_code"),
      ),
    )
    tx.rollback_to_savepoint("sp_uq")
    assert_eq(tx.last_constraint_name(), None)

    tx.savepoint("sp_chk")
    let chk_err = try {
      let _ = tx.execute(
        "INSERT INTO parents (id, code, amount) VALUES ('p3', 'C3', -5)",
        [],
      )
      None
    } catch {
      err => Some(err)
    }
    guard chk_err is Some(err) else { fail("expected 23514 check violation") }
    assert_eq(tx.last_constraint_name(), Some("chk_parent_nonneg"))
    assert_eq(
      err.classify(constraint_hint=tx.last_constraint_name()),
      @driver.DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23514"),
        constraint=Some("chk_parent_nonneg"),
      ),
    )
    tx.rollback_to_savepoint("sp_chk")
    assert_eq(tx.last_constraint_name(), None)

    tx.savepoint("sp_fk")
    let _ = tx.execute(
      "INSERT INTO children (id, parent_id) VALUES ('c1', 'missing_parent')",
      [],
    )
    assert_eq(tx.last_constraint_name(), None)
    let fk_imm_err = try {
      let _ = tx.execute("SET CONSTRAINTS ALL IMMEDIATE", [])
      None
    } catch {
      err => Some(err)
    }
    guard fk_imm_err is Some(err) else {
      fail(
        "expected deferred 23503 FK violation on SET CONSTRAINTS ALL IMMEDIATE",
      )
    }
    assert_eq(tx.last_constraint_name(), Some("fk_child_parent_deferred"))
    assert_eq(
      err.classify(constraint_hint=tx.last_constraint_name()),
      @driver.DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23503"),
        constraint=Some("fk_child_parent_deferred"),
      ),
    )
    tx.rollback_to_savepoint("sp_fk")
    assert_eq(tx.last_constraint_name(), None)

    // Subsequent clean statement keeps slot cleared.
    let _ = tx.query("SELECT 1", [])
    assert_eq(tx.last_constraint_name(), None)
    db.commit(tx)

    // 2. Deferred FK violation raised at COMMIT time preserves tx.last_constraint_name().
    let tx2 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = tx2.execute(
      "INSERT INTO children (id, parent_id) VALUES ('c2', 'still_missing')",
      [],
    )
    let commit_err = try {
      db.commit(tx2)
      None
    } catch {
      err => Some(err)
    }
    guard commit_err is Some(err) else {
      fail("expected deferred 23503 FK violation at COMMIT")
    }
    assert_eq(tx2.last_constraint_name(), Some("fk_child_parent_deferred"))
    assert_eq(
      err.classify(
        during_commit=true,
        constraint_hint=tx2.last_constraint_name(),
      ),
      @driver.DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23503"),
        constraint=Some("fk_child_parent_deferred"),
      ),
    )
  })
}

///|
async test "postgres: NUMERIC(38, 4) values exceeding Int64::MAX round-trip via BigInt helpers and CountingDriver tracks metrics" {
  @driver.with_isolated_pg_db("pg_wide_dec_counting", max_connections=2, async fn(
    pg,
  ) {
    let counting = @driver.CountingDriver::new(pg)
    let db : &@driver.DatabaseDriver = counting

    let _ = db.execute(
      "CREATE TABLE wide_ledger (id TEXT PRIMARY KEY, total NUMERIC(38, 4) NOT NULL)",
      [],
    )
    counting.reset()
    assert_eq(counting.tx_attempts(), 0)
    assert_eq(counting.committed_tx(), 0)
    assert_eq(counting.sql_count(), 0)

    let wide_unscaled : @bigint.BigInt = 180000000000000000012345N
    let param = @driver.SqlValue::decimal_from_unscaled(wide_unscaled, scale=4)

    let tx = db.begin_transaction(@driver.IsolationLevel::Serializable)
    let _ = tx.execute(
      "INSERT INTO wide_ledger (id, total)\n  VALUES ($1, $2::numeric)",
      [@driver.SqlValue::Text("row1"), param],
    )
    let rows = tx.query(
      "SELECT   total   FROM   wide_ledger   WHERE   id = $1",
      [@driver.SqlValue::Text("row1")],
    )
    db.commit(tx)

    assert_eq(rows.length(), 1)
    assert_eq(
      rows[0].get("total").bind(@driver.SqlValue::as_decimal_unscaled),
      Some((wide_unscaled, 4)),
    )

    let snap = counting.snapshot()
    assert_eq(snap.tx_attempts, 1)
    assert_eq(snap.committed_tx, 1)
    assert_eq(snap.rolled_back_tx, 0)
    assert_eq(snap.sql_count, 2)
    assert_eq(snap.max_bound_params_per_stmt, 2)
    assert_eq(snap.total_bound_params, 3)
    assert_eq(snap.normalized_sql_templates.length(), 2)
    assert_eq(
      snap.normalized_sql_templates[0],
      "INSERT INTO wide_ledger (id, total) VALUES ($1, $2::numeric)",
    )
    assert_eq(
      snap.normalized_sql_templates[1],
      "SELECT total FROM wide_ledger WHERE id = $1",
    )

    // Rollback accounting
    let tx_rb = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = tx_rb.query("SELECT 1", [])
    db.rollback(tx_rb)
    assert_eq(counting.tx_attempts(), 2)
    assert_eq(counting.committed_tx(), 1)
    assert_eq(counting.rolled_back_tx(), 1)
    assert_eq(counting.sql_count(), 3)
  })
}

///|
async test "postgres: live 40001 serialization failure and 40P01 deadlock classify as RetryableConflict" {
  @driver.with_isolated_pg_db("pg_retry_40001_40p01", max_connections=4, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute(
      "CREATE TABLE lock_pair (id TEXT PRIMARY KEY, v INT NOT NULL)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO lock_pair (id, v) VALUES ('a', 1), ('b', 1)",
      [],
    )

    // 1. Live 40001 serialization failure under SERIALIZABLE write skew.
    let tx1 = db.begin_transaction(@driver.IsolationLevel::Serializable)
    let tx2 = db.begin_transaction(@driver.IsolationLevel::Serializable)
    let _ = tx1.query("SELECT v FROM lock_pair WHERE id = 'a'", [])
    let _ = tx2.query("SELECT v FROM lock_pair WHERE id = 'b'", [])
    let _ = tx1.execute("UPDATE lock_pair SET v = 2 WHERE id = 'b'", [])
    let _ = tx2.execute("UPDATE lock_pair SET v = 2 WHERE id = 'a'", [])
    db.commit(tx1)
    let ser_err = try {
      db.commit(tx2)
      None
    } catch {
      err => Some(err)
    }
    guard ser_err is Some(err) else {
      fail("expected 40001 serialization failure")
    }
    assert_eq(
      err.classify(during_commit=true),
      @driver.DriverFailureKind::RetryableConflict,
    )

    // 2. Live 40P01 deadlock across two concurrent transactions.
    let dtx1 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let dtx2 = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = dtx1.execute("UPDATE lock_pair SET v = 10 WHERE id = 'a'", [])
    let _ = dtx2.execute("UPDATE lock_pair SET v = 10 WHERE id = 'b'", [])
    let mut deadlock_err : @driver.DriverError? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = dtx1.execute("UPDATE lock_pair SET v = 11 WHERE id = 'b'", []) catch {
          err => {
            deadlock_err = Some(err)
            @driver.ExecResult::new(rows_affected=0L)
          }
        }
      })
      group.spawn_bg(async fn() {
        @async.sleep(30)
        let _ = dtx2.execute("UPDATE lock_pair SET v = 11 WHERE id = 'a'", []) catch {
          err => {
            deadlock_err = Some(err)
            @driver.ExecResult::new(rows_affected=0L)
          }
        }
      })
    })
    db.rollback(dtx1) catch {
      _ => ()
    }
    db.rollback(dtx2) catch {
      _ => ()
    }
    guard deadlock_err is Some(err) else {
      fail("expected 40P01 deadlock error")
    }
    assert_eq(err.classify(), @driver.DriverFailureKind::RetryableConflict)
  })
}

///|
async test "hardening e02: CountingTxConn records successful savepoint, release_savepoint, and rollback_to_savepoint without recording failed ones" {
  // 1. SQLite in-memory check (runs identically on native & js)
  {
    let sqlite = @driver.SqliteDriver::open_memory()
    let counting = @driver.CountingDriver::new(sqlite)
    let db : &@driver.DatabaseDriver = counting
    let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    tx.savepoint("sp_one")
    tx.rollback_to_savepoint("sp_one")
    tx.release_savepoint("sp_one")
    let mut bad_rejected = false
    tx.savepoint("bad; DROP TABLE x") catch {
      _ => bad_rejected = true
    }
    assert_true(bad_rejected)
    db.commit(tx)
    let snap = counting.snapshot()
    assert_eq(
      snap.sql_count,
      3,
      msg="SQLite CountingTxConn must record 3 successful savepoint statements, got \{snap.sql_count}",
    )
    assert_eq(
      snap.normalized_sql_templates,
      ReadOnlyArray::from_array([
        "SAVEPOINT sp_one", "ROLLBACK TO SAVEPOINT sp_one", "RELEASE SAVEPOINT sp_one",
      ]),
    )
    db.close()
  }

  // 2. Live PostgreSQL 18.7 check (runs identically on native & js)
  @driver.with_isolated_pg_db("e02_counting_sp", max_connections=2, async fn(
    pg,
  ) {
    let counting = @driver.CountingDriver::new(pg)
    let db : &@driver.DatabaseDriver = counting
    let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    tx.savepoint("sp_pg")
    tx.rollback_to_savepoint("sp_pg")
    tx.release_savepoint("sp_pg")
    let mut bad_rejected = false
    tx.release_savepoint("nonexistent_sp_that_fails") catch {
      _ => bad_rejected = true
    }
    assert_true(bad_rejected)
    db.rollback(tx)
    let snap = counting.snapshot()
    assert_eq(
      snap.sql_count,
      3,
      msg="PG CountingTxConn must record 3 successful savepoint statements and skip failed release_savepoint, got \{snap.sql_count}",
    )
    assert_eq(
      snap.normalized_sql_templates,
      ReadOnlyArray::from_array([
        "SAVEPOINT sp_pg", "ROLLBACK TO SAVEPOINT sp_pg", "RELEASE SAVEPOINT sp_pg",
      ]),
    )
  })
}
