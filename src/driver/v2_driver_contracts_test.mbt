///|
priv struct DefaultAdvisoryOnlyDriver {
  caps : @driver.DriverCapability
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn dialect(_self) {
  @driver.Dialect::Sqlite
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn capabilities(
  self,
) {
  self.caps
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn query(
  _self,
  _sql,
  _params,
) {
  []
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn execute(
  _self,
  _sql,
  _params,
) {
  @driver.ExecResult::new(rows_affected=0L)
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn begin_transaction(
  _self,
  _iso,
) {
  raise @driver.DriverError::Unsupported("mock")
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn commit(
  _self,
  _tx,
) {
  ()
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn rollback(
  _self,
  _tx,
) {
  ()
}

///|
impl @driver.DatabaseDriver for DefaultAdvisoryOnlyDriver with fn close(_self) {
  ()
}

///|
priv enum DriverC01Fault {
  TreatNumericAsText
  IgnoreCheckViolation
  SkipAdvisoryContention
}

///|
priv struct FaultyC01Adapter {
  inner : &@driver.DatabaseDriver
  fault : DriverC01Fault
}

///|
priv struct DummyAdvisoryHandle {
  key : Int64
  mut held : Bool
}

///|
impl @driver.AdvisoryLockHandle for DummyAdvisoryHandle with fn lock_key(self) {
  self.key
}

///|
impl @driver.AdvisoryLockHandle for DummyAdvisoryHandle with fn is_held(self) {
  self.held
}

///|
impl @driver.AdvisoryLockHandle for DummyAdvisoryHandle with fn release(self) {
  self.held = false
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn query(
  self,
  sql,
  params,
) {
  let rows = self.inner.query(sql, params)
  match self.fault {
    DriverC01Fault::TreatNumericAsText => {
      let mutated : Array[@driver.SqlRow] = []
      for row in rows {
        let vals : Array[@driver.SqlValue] = []
        for v in row.values {
          match v {
            @driver.SqlValue::Decimal(d) =>
              vals.push(@driver.SqlValue::Text(d.to_string()))
            other => vals.push(other)
          }
        }
        mutated.push(@driver.SqlRow::new(row.columns, vals))
      }
      mutated
    }
    _ => rows
  }
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params) catch {
    @driver.DriverError::CheckViolation(message~, ..) as err =>
      match self.fault {
        DriverC01Fault::IgnoreCheckViolation =>
          raise @driver.DriverError::QueryFailed(sqlstate=None, message~)
        _ => raise err
      }
    other => raise other
  }
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn begin_transaction(
  self,
  iso,
) {
  self.inner.begin_transaction(iso)
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for FaultyC01Adapter with fn try_acquire_advisory_lock(
  self,
  key,
) {
  let res = self.inner.try_acquire_advisory_lock(key)
  match (self.fault, res) {
    (DriverC01Fault::SkipAdvisoryContention, None) =>
      Some(DummyAdvisoryHandle::{ key, held: true, })
    _ => res
  }
}

///|
async fn verify_driver_c01_oracle(
  db : &@driver.DatabaseDriver,
) -> Result[Unit, String] {
  let is_pg = db.dialect() == @driver.Dialect::Postgres
  let tbl = "c01_oracle_ledger"
  let create_sql = if is_pg {
    "CREATE TABLE " +
    tbl +
    " (id TEXT PRIMARY KEY, a NUMERIC(18, 6) NOT NULL, b NUMERIC(18, 6) NOT NULL, c NUMERIC(18, 6) NOT NULL, CONSTRAINT \"axiom_chk_oracle_sum\" CHECK (a + b <= c))"
  } else {
    "CREATE TABLE " +
    tbl +
    " (id TEXT PRIMARY KEY, a INTEGER NOT NULL, b INTEGER NOT NULL, c INTEGER NOT NULL, CONSTRAINT \"axiom_chk_oracle_sum\" CHECK (a + b <= c))"
  }
  let _ = db.execute("DROP TABLE IF EXISTS " + tbl, []) catch {
    _ => return Err("drop failed")
  }
  let _ = db.execute(create_sql, []) catch { _ => return Err("create failed") }

  // 1. Decimal OID 1700 decoding + numeric ordering on PostgreSQL
  if is_pg {
    let vals : Array[(String, String, String, String)] = [
      ("r1", "10.000000", "0.000000", "20.000000"),
      ("r2", "9.500000", "0.500000", "20.000000"),
      ("r3", "-12.500000", "2.500000", "0.000000"),
    ]
    for item in vals {
      let (id, a_s, b_s, c_s) = item
      let da = @core.DecimalValue::from_string(a_s) catch {
        _ => return Err("invalid decimal a")
      }
      let dbv = @core.DecimalValue::from_string(b_s) catch {
        _ => return Err("invalid decimal b")
      }
      let dc = @core.DecimalValue::from_string(c_s) catch {
        _ => return Err("invalid decimal c")
      }
      let _ = db.execute(
        "INSERT INTO " + tbl + " (id, a, b, c) VALUES ($1, $2, $3, $4)",
        [
          @driver.SqlValue::Text(id),
          @driver.SqlValue::Decimal(da),
          @driver.SqlValue::Decimal(dbv),
          @driver.SqlValue::Decimal(dc),
        ],
      ) catch {
        _ => return Err("insert valid row failed")
      }
    }
    let ordered = db.query("SELECT id, a FROM " + tbl + " ORDER BY a ASC", []) catch {
      _ => return Err("order query failed")
    }
    if ordered.length() != 3 {
      return Err("expected 3 rows")
    }
    let expected_a = ["-12.500000", "9.500000", "10.000000"]
    for i = 0; i < 3; i = i + 1 {
      match ordered[i].get("a") {
        Some(@driver.SqlValue::Decimal(d)) =>
          if d.to_string() != expected_a[i] {
            return Err(
              "decimal mismatch at index " +
              i.to_string() +
              ": got " +
              d.to_string(),
            )
          }
        _ => return Err("expected SqlValue::Decimal for PG OID 1700")
      }
    }
  }

  // 2. CheckViolation classification with constraint name extraction
  let check_sql = if is_pg {
    "INSERT INTO " + tbl + " (id, a, b, c) VALUES ($1, $2, $3, $4)"
  } else {
    "INSERT INTO " + tbl + " (id, a, b, c) VALUES (?, ?, ?, ?)"
  }
  let bad_params : Array[@driver.SqlValue] = if is_pg {
    let a = @core.DecimalValue::from_string("8.000000") catch {
      _ => return Err("invalid bad a")
    }
    let b = @core.DecimalValue::from_string("5.000000") catch {
      _ => return Err("invalid bad b")
    }
    let c = @core.DecimalValue::from_string("10.000000") catch {
      _ => return Err("invalid bad c")
    }
    [
      @driver.SqlValue::Text("bad_chk"),
      @driver.SqlValue::Decimal(a),
      @driver.SqlValue::Decimal(b),
      @driver.SqlValue::Decimal(c),
    ]
  } else {
    [
      @driver.SqlValue::Text("bad_chk"),
      @driver.SqlValue::Int(8000000L),
      @driver.SqlValue::Int(5000000L),
      @driver.SqlValue::Int(10000000L),
    ]
  }
  let mut saw_check_violation = false
  try {
    let _ = db.execute(check_sql, bad_params)
  } catch {
    @driver.DriverError::CheckViolation(constraint=Some(name), ..) =>
      if name == "axiom_chk_oracle_sum" {
        saw_check_violation = true
      } else {
        return Err("unexpected check constraint name: " + name)
      }
    _ =>
      return Err("expected DriverError::CheckViolation(axiom_chk_oracle_sum)")
  }
  if !saw_check_violation {
    return Err("CHECK constraint violation unexpectedly succeeded")
  }

  // 3. Advisory lock mutual exclusion & clean release
  let lock_key = 900101L
  let first_opt = db.try_acquire_advisory_lock(lock_key) catch {
    _ => return Err("first advisory lock failed")
  }
  let first = match first_opt {
    Some(h) => h
    None => return Err("expected first advisory lock acquisition to succeed")
  }
  if !first.is_held() || first.lock_key() != lock_key {
    first.release() catch {
      _ => ()
    }
    return Err("first advisory lock handle metadata invalid")
  }
  let contended = db.try_acquire_advisory_lock(lock_key) catch {
    _ => {
      first.release() catch {
        _ => ()
      }
      return Err("contended advisory lock raised")
    }
  }
  match contended {
    Some(bad_h) => {
      bad_h.release() catch {
        _ => ()
      }
      first.release() catch {
        _ => ()
      }
      return Err("contended advisory lock falsely succeeded")
    }
    None => ()
  }
  first.release() catch {
    _ => return Err("first advisory lock release failed")
  }
  if first.is_held() {
    return Err("advisory lock handle still reported is_held after release")
  }
  Ok(())
}

///|
async test "DriverCapability v2 flags, check helpers, and default DatabaseDriver advisory lock fallback" {
  let sqlite_cap = @driver.DriverCapability::sqlite()
  assert_false(sqlite_cap.supports_for_update_skip_locked)
  assert_false(sqlite_cap.supports_for_share)
  assert_false(sqlite_cap.supports_advisory_locks)
  assert_eq(sqlite_cap.max_decimal_precision, Some(18))

  // SQLite precision boundary: 18 allowed, 19 rejected with Unsupported
  sqlite_cap.check_decimal_precision(18)
  let mut saw_prec_err = false
  sqlite_cap.check_decimal_precision(19) catch {
    @driver.DriverError::Unsupported(_) => saw_prec_err = true
    _ => ()
  }
  assert_true(saw_prec_err)

  let mut saw_skip_locked_err = false
  sqlite_cap.check_for_update_skip_locked() catch {
    @driver.DriverError::TransactionCapability(_) => saw_skip_locked_err = true
    _ => ()
  }
  assert_true(saw_skip_locked_err)

  let mut saw_for_share_err = false
  sqlite_cap.check_for_share() catch {
    @driver.DriverError::TransactionCapability(_) => saw_for_share_err = true
    _ => ()
  }
  assert_true(saw_for_share_err)

  let mut saw_adv_cap_err = false
  sqlite_cap.check_advisory_locks() catch {
    @driver.DriverError::Unsupported(_) => saw_adv_cap_err = true
    _ => ()
  }
  assert_true(saw_adv_cap_err)

  let pg_cap = @driver.DriverCapability::postgres()
  assert_true(pg_cap.supports_for_update_skip_locked)
  assert_true(pg_cap.supports_for_share)
  assert_true(pg_cap.supports_advisory_locks)
  assert_eq(pg_cap.max_decimal_precision, None)
  pg_cap.check_for_update_skip_locked()
  pg_cap.check_for_share()
  pg_cap.check_advisory_locks()
  pg_cap.check_decimal_precision(18)
  pg_cap.check_decimal_precision(38)

  // Default DatabaseDriver::try_acquire_advisory_lock raises Unsupported
  let mock : &@driver.DatabaseDriver = DefaultAdvisoryOnlyDriver::{
    caps: sqlite_cap,
  }
  let mut saw_default_unsupported = false
  try {
    let _ = mock.try_acquire_advisory_lock(1L)
  } catch {
    @driver.DriverError::Unsupported(_) => saw_default_unsupported = true
    _ => ()
  }
  assert_true(saw_default_unsupported)
}

///|
async test "SQLite Decimal rejection, CheckViolation rollback, and advisory lock lifecycle" {
  let d = @core.DecimalValue::from_string("123.450000")
  let sv = @driver.SqlValue::Decimal(d)
  assert_eq(sv.as_decimal(), Some(d))
  // Decimal must not silently degrade to IEEE-754 Double or Text/Int
  assert_eq(sv.as_float(), None)
  assert_eq(sv.as_int(), None)
  assert_eq(sv.as_text(), None)
  assert_eq(@driver.SqlValue::Int(42L).as_decimal(), None)

  let sqlite = @driver.SqliteDriver::open_memory()
  let db : &@driver.DatabaseDriver = sqlite
  let _ = db.execute(
    "CREATE TABLE ledger (id TEXT PRIMARY KEY, a INTEGER NOT NULL, b INTEGER NOT NULL, cap INTEGER NOT NULL, CONSTRAINT \"axiom_chk_ledger_sum\" CHECK (a + b <= cap))",
    [],
  )

  // Direct SqlValue::Decimal binding on SQLite is structurally rejected with Unsupported
  let mut saw_sqlite_dec_unsupported = false
  try {
    let _ = db.query("SELECT ?", [sv])
  } catch {
    @driver.DriverError::Unsupported(_) => saw_sqlite_dec_unsupported = true
    _ => ()
  }
  assert_true(saw_sqlite_dec_unsupported)

  // CheckViolation inside transaction rolls back prior valid insert
  let mut saw_check = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
      tx,
    ) {
      let _ = tx.execute(
        "INSERT INTO ledger (id, a, b, cap) VALUES (?, ?, ?, ?)",
        [
          @driver.SqlValue::Text("ok_row"),
          @driver.SqlValue::Int(4000000L),
          @driver.SqlValue::Int(5000000L),
          @driver.SqlValue::Int(10000000L),
        ],
      )
      let _ = tx.execute(
        "INSERT INTO ledger (id, a, b, cap) VALUES (?, ?, ?, ?)",
        [
          @driver.SqlValue::Text("bad_row"),
          @driver.SqlValue::Int(7000000L),
          @driver.SqlValue::Int(5000000L),
          @driver.SqlValue::Int(10000000L),
        ],
      )
    })
  } catch {
    @driver.DriverError::CheckViolation(constraint~, ..) => {
      assert_eq(constraint, Some("axiom_chk_ledger_sum"))
      saw_check = true
    }
    _ => ()
  }
  assert_true(saw_check)
  let remaining = db.query("SELECT COUNT(*) AS cnt FROM ledger", [])
  assert_eq(remaining[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

  // SQLite advisory lock contention, release, idempotent release, and close cleanup
  let h1 = match db.try_acquire_advisory_lock(55501L) {
    Some(h) => h
    None => fail("expected SQLite advisory lock acquisition")
  }
  assert_eq(h1.lock_key(), 55501L)
  assert_true(h1.is_held())
  assert_eq(sqlite.active_advisory_lock_count(), 1)
  assert_true(db.try_acquire_advisory_lock(55501L) is None)

  // Independent key succeeds concurrently
  let h2 = match db.try_acquire_advisory_lock(55502L) {
    Some(h) => h
    None => fail("expected independent SQLite advisory lock acquisition")
  }
  assert_eq(sqlite.active_advisory_lock_count(), 2)

  // Independent :memory: SQLite instance has separate lock scope
  let other_mem : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let h_other = match other_mem.try_acquire_advisory_lock(55501L) {
    Some(h) => h
    None => fail("expected separate :memory: SQLite DB to acquire same key")
  }
  h_other.release()
  other_mem.close()

  // Explicit release + idempotent second release + re-acquire
  h1.release()
  assert_false(h1.is_held())
  assert_eq(sqlite.active_advisory_lock_count(), 1)
  h1.release() // idempotent
  let h1_re = match db.try_acquire_advisory_lock(55501L) {
    Some(h) => h
    None => fail("expected SQLite advisory lock re-acquisition after release")
  }
  assert_true(h1_re.is_held())

  // Close releases all still-held locks cleanly
  db.close()
  assert_false(h1_re.is_held())
  assert_false(h2.is_held())
  assert_eq(sqlite.active_advisory_lock_count(), 0)
}

///|
async test "PostgreSQL OID 1700 Decimal precision, CheckViolation rollback, and session-level AdvisoryLock auto-unlock" {
  let _ : Unit = @driver.with_isolated_pg_db("v2_c01_driver", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let _ = db.execute(
      "CREATE TABLE pg_ledger (id TEXT PRIMARY KEY, amount NUMERIC(18, 6) NOT NULL, bonus NUMERIC(18, 6) NOT NULL, ceiling NUMERIC(18, 6) NOT NULL, big_dec NUMERIC(38, 10), CONSTRAINT \"axiom_chk_pg_ledger_cap\" CHECK (amount + bonus <= ceiling))",
      [],
    )

    let samples : Array[(String, String, String, String, String)] = [
      (
        "neg", "-12.500000", "2.500000", "0.000000", "-99999999999999999999999999.1234567890",
      ),
      ("zero", "0.000000", "0.000000", "0.000000", "0.0000000000"),
      (
        "nine_half", "9.500000", "0.500000", "10.000000", "1234567890123456789012345678.0000000001",
      ),
      (
        "ten", "10.000000", "0.000000", "10.000000", "1234567890123456789012345678.0000000002",
      ),
      (
        "high18", "999999999999.999998", "0.000001", "999999999999.999999", "9999999999999999999999999999.9999999999",
      ),
    ]
    for s in samples {
      let (id, a, b, c, big) = s
      let _ = db.execute(
        "INSERT INTO pg_ledger (id, amount, bonus, ceiling, big_dec) VALUES ($1, $2, $3, $4, $5)",
        [
          @driver.SqlValue::Text(id),
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string(a)),
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string(b)),
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string(c)),
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string(big)),
        ],
      )
    }

    // Verify exact OID 1700 decoding, scale preservation, numeric ORDER BY ("9.500000" < "10.000000"),
    // and 38-digit precision without IEEE-754 Double truncation
    let rows = db.query(
      "SELECT id, amount, big_dec FROM pg_ledger ORDER BY amount ASC",
      [],
    )
    assert_eq(rows.length(), 5)
    let expected_ids = ["neg", "zero", "nine_half", "ten", "high18"]
    let expected_amounts = [
      "-12.500000", "0.000000", "9.500000", "10.000000", "999999999999.999998",
    ]
    let expected_bigs = [
      "-99999999999999999999999999.1234567890", "0.0000000000", "1234567890123456789012345678.0000000001",
      "1234567890123456789012345678.0000000002", "9999999999999999999999999999.9999999999",
    ]
    for i = 0; i < 5; i = i + 1 {
      assert_eq(
        rows[i].get("id"),
        Some(@driver.SqlValue::Text(expected_ids[i])),
      )
      assert_eq(
        rows[i].get("amount"),
        Some(
          @driver.SqlValue::Decimal(
            @core.DecimalValue::from_string(expected_amounts[i]),
          ),
        ),
      )
      assert_eq(
        rows[i].get("big_dec"),
        Some(
          @driver.SqlValue::Decimal(
            @core.DecimalValue::from_string(expected_bigs[i]),
          ),
        ),
      )
    }

    // SQL aggregates SUM / MIN / MAX return exact OID 1700 DecimalValue
    let agg = db.query(
      "SELECT SUM(amount) AS s, MIN(amount) AS mn, MAX(amount) AS mx FROM pg_ledger",
      [],
    )
    assert_eq(
      agg[0].get("s"),
      Some(
        @driver.SqlValue::Decimal(
          @core.DecimalValue::from_string("1000000000006.999998"),
        ),
      ),
    )
    assert_eq(
      agg[0].get("mn"),
      Some(
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("-12.500000")),
      ),
    )
    assert_eq(
      agg[0].get("mx"),
      Some(
        @driver.SqlValue::Decimal(
          @core.DecimalValue::from_string("999999999999.999998"),
        ),
      ),
    )

    // CheckViolation inside PostgreSQL transaction rolls back prior valid write
    let mut saw_pg_check = false
    try {
      let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
        tx,
      ) {
        let _ = tx.execute(
          "INSERT INTO pg_ledger (id, amount, bonus, ceiling) VALUES ($1, $2, $3, $4)",
          [
            @driver.SqlValue::Text("tx_valid"),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("1.000000"),
            ),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("2.000000"),
            ),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("5.000000"),
            ),
          ],
        )
        let _ = tx.execute(
          "INSERT INTO pg_ledger (id, amount, bonus, ceiling) VALUES ($1, $2, $3, $4)",
          [
            @driver.SqlValue::Text("tx_violates"),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("4.000000"),
            ),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("2.000000"),
            ),
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("5.000000"),
            ),
          ],
        )
      })
    } catch {
      @driver.DriverError::CheckViolation(constraint~, ..) => {
        assert_eq(constraint, Some("axiom_chk_pg_ledger_cap"))
        saw_pg_check = true
      }
      _ => ()
    }
    assert_true(saw_pg_check)
    let after_rb = db.query(
      "SELECT COUNT(*) AS cnt FROM pg_ledger WHERE id = $1",
      [@driver.SqlValue::Text("tx_valid")],
    )
    assert_eq(after_rb[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

    // Session-level PostgreSQL Advisory Lock across two independent PostgresDrivers
    let peer = @driver.PostgresDriver::open(pg.url(), max_connections=4)
    let peer_db : &@driver.DatabaseDriver = peer
    let lock_key = 88442211L
    let lock_a = match db.try_acquire_advisory_lock(lock_key) {
      Some(h) => h
      None => fail("expected driver A to acquire PG advisory lock")
    }
    assert_eq(lock_a.lock_key(), lock_key)
    assert_true(lock_a.is_held())
    assert_eq(pg.active_advisory_lock_count(), 1)

    // Contended from peer connection AND from another pooled connection on pg itself
    assert_true(peer_db.try_acquire_advisory_lock(lock_key) is None)
    assert_eq(peer.active_advisory_lock_count(), 0)
    assert_true(db.try_acquire_advisory_lock(lock_key) is None)
    assert_eq(pg.active_advisory_lock_count(), 1)

    // Different key succeeds on peer concurrently
    let lock_other = match peer_db.try_acquire_advisory_lock(lock_key + 1L) {
      Some(h) => h
      None => fail("expected peer to acquire independent PG advisory lock")
    }
    assert_eq(peer.active_advisory_lock_count(), 1)

    // Explicit release frees lock immediately for peer; second release is idempotent
    lock_a.release()
    assert_false(lock_a.is_held())
    assert_eq(pg.active_advisory_lock_count(), 0)
    lock_a.release()
    let lock_b = match peer_db.try_acquire_advisory_lock(lock_key) {
      Some(h) => h
      None => fail("expected peer to acquire PG advisory lock after release")
    }
    assert_true(lock_b.is_held())
    lock_b.release()
    lock_other.release()

    // Physical disconnect auto-unlock: third driver acquires lock, closes WITHOUT release(),
    // and peer immediately acquires the same lock key!
    let crash_driver = @driver.PostgresDriver::open(pg.url(), max_connections=2)
    let crash_db : &@driver.DatabaseDriver = crash_driver
    let crash_key = 88442299L
    let crash_lock = match crash_db.try_acquire_advisory_lock(crash_key) {
      Some(h) => h
      None => fail("expected crash_driver to acquire PG advisory lock")
    }
    assert_true(crash_lock.is_held())
    assert_true(peer_db.try_acquire_advisory_lock(crash_key) is None)
    // Close without calling crash_lock.release()
    crash_db.close()
    assert_false(crash_lock.is_held())
    assert_eq(crash_driver.active_advisory_lock_count(), 0)
    // Peer immediately acquires the automatically released PG session lock
    let recovered = match peer_db.try_acquire_advisory_lock(crash_key) {
      Some(h) => h
      None =>
        fail(
          "expected PG advisory lock to auto-release immediately when owning driver closed",
        )
    }
    assert_true(recovered.is_held())
    recovered.release()
    peer_db.close()
  })
}

///|
async test "Bad-truth negative sensitivity self-check for driver capability/Decimal/CheckConstraint oracle (SQLite + PostgreSQL)" {
  // 1. SQLite positive + negative fault checks
  let sqlite_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_true(verify_driver_c01_oracle(sqlite_db) is Ok(_))
  let sqlite_bad_check : &@driver.DatabaseDriver = FaultyC01Adapter::{
    inner: sqlite_db,
    fault: DriverC01Fault::IgnoreCheckViolation,
  }
  assert_true(verify_driver_c01_oracle(sqlite_bad_check) is Err(_))
  let sqlite_bad_lock : &@driver.DatabaseDriver = FaultyC01Adapter::{
    inner: sqlite_db,
    fault: DriverC01Fault::SkipAdvisoryContention,
  }
  assert_true(verify_driver_c01_oracle(sqlite_bad_lock) is Err(_))
  sqlite_db.close()

  // 2. PostgreSQL positive + all 3 negative fault checks (OID 1700 Text degradation, CheckViolation, AdvisoryLock)
  let _ : Unit = @driver.with_isolated_pg_db("v2_c01_qual", async fn(pg) {
    let pg_db : &@driver.DatabaseDriver = pg
    assert_true(verify_driver_c01_oracle(pg_db) is Ok(_))

    let pg_bad_dec : &@driver.DatabaseDriver = FaultyC01Adapter::{
      inner: pg_db,
      fault: DriverC01Fault::TreatNumericAsText,
    }
    assert_true(verify_driver_c01_oracle(pg_bad_dec) is Err(_))

    let pg_bad_check : &@driver.DatabaseDriver = FaultyC01Adapter::{
      inner: pg_db,
      fault: DriverC01Fault::IgnoreCheckViolation,
    }
    assert_true(verify_driver_c01_oracle(pg_bad_check) is Err(_))

    let pg_bad_lock : &@driver.DatabaseDriver = FaultyC01Adapter::{
      inner: pg_db,
      fault: DriverC01Fault::SkipAdvisoryContention,
    }
    assert_true(verify_driver_c01_oracle(pg_bad_lock) is Err(_))
  })
}
