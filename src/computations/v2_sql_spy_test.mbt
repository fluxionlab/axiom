///|
/// Reusable white-box SQL interceptor driver (`CompSqlSpyDriver`) for Axiom v2
/// computation contract verification across SQLite and PostgreSQL (`native` + `js`).
/// Transparently forwards all queries, executes, transactions, and savepoints while
/// recording every SQL statement for exact pushdown, row-lock, and zero-scan assertions.
priv struct CompSqlEntry {
  sql : String
  in_tx : Bool
}

///|
priv struct CompSqlSpyTx {
  inner : &@driver.TransactionConn
  entries : Array[CompSqlEntry]
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn query(self, sql, params) {
  self.entries.push({ sql, in_tx: true, })
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn execute(self, sql, params) {
  self.entries.push({ sql, in_tx: true, })
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for CompSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct CompSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  entries : Array[CompSqlEntry]
}

///|
fn CompSqlSpyDriver::new(inner : &@driver.DatabaseDriver) -> CompSqlSpyDriver {
  { inner, entries: [], }
}

///|
fn CompSqlSpyDriver::reset(self : CompSqlSpyDriver) -> Unit {
  self.entries.clear()
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn query(
  self,
  sql,
  params,
) {
  self.entries.push({ sql, in_tx: false, })
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.entries.push({ sql, in_tx: false, })
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let wrapped : CompSqlSpyTx = { inner: tx, entries: self.entries, }
  (wrapped : &@driver.TransactionConn)
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for CompSqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
fn spy_ascii_upper(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch >= 'a' && ch <= 'z' {
      let code = ch.to_int() - 32
      buf.write_char(code.unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn spy_sql_targets_quoted_table(sql : String, table_name : String) -> Bool {
  let quoted = "\"" + table_name + "\""
  sql.contains(quoted)
}

///|
fn spy_sql_starts_with(sql : String, keyword_upper : String) -> Bool {
  let trimmed = sql.trim().to_owned()
  spy_ascii_upper(trimmed).has_prefix(keyword_upper)
}

///|
fn CompSqlSpyDriver::count_selects_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let mut n = 0
  for e in self.entries {
    if spy_sql_starts_with(e.sql, "SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_selects_with_limit_1_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let mut n = 0
  for e in self.entries {
    let up = spy_ascii_upper(e.sql.trim().to_owned())
    if up.has_prefix("SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) &&
      up.contains("LIMIT 1") {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_updates_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let target = "UPDATE \"" + table_name + "\""
  let mut n = 0
  for e in self.entries {
    if e.sql.trim().to_owned().has_prefix(target) {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_atomic_delta_updates_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let target = "UPDATE \"" + table_name + "\""
  let mut n = 0
  for e in self.entries {
    let trimmed = e.sql.trim().to_owned()
    let up = spy_ascii_upper(trimmed)
    if trimmed.has_prefix(target) &&
      up.contains("COALESCE(") &&
      up.contains(" + ") {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_deletes_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let target = "DELETE FROM \"" + table_name + "\""
  let mut n = 0
  for e in self.entries {
    if e.sql.trim().to_owned().has_prefix(target) {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_inserts_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let target = "INSERT INTO \"" + table_name + "\""
  let mut n = 0
  for e in self.entries {
    if e.sql.trim().to_owned().has_prefix(target) {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_for_update_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let mut n = 0
  for e in self.entries {
    let up = spy_ascii_upper(e.sql.trim().to_owned())
    if up.has_prefix("SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) &&
      up.contains("FOR UPDATE") {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_for_share_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let mut n = 0
  for e in self.entries {
    let up = spy_ascii_upper(e.sql.trim().to_owned())
    if up.has_prefix("SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) &&
      up.contains("FOR SHARE") {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::last_write_index_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let ins = "INSERT INTO \"" + table_name + "\""
  let upd = "UPDATE \"" + table_name + "\""
  let del = "DELETE FROM \"" + table_name + "\""
  let mut last = -1
  for i = 0; i < self.entries.length(); i = i + 1 {
    let trimmed = self.entries[i].sql.trim().to_owned()
    if trimmed.has_prefix(ins) ||
      trimmed.has_prefix(upd) ||
      trimmed.has_prefix(del) {
      last = i
    }
  }
  last
}

///|
/// Counts `SELECT` statements targeting `table_name` issued strictly AFTER the
/// last write (`INSERT`/`UPDATE`/`DELETE`) on `table_name`, isolating queries
/// issued by computation propagation from `ERStorage`'s pre-write `old_record` fetch.
fn CompSqlSpyDriver::count_selects_after_write_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let start = self.last_write_index_on(table_name) + 1
  let mut n = 0
  for i = start; i < self.entries.length(); i = i + 1 {
    let e = self.entries[i]
    if spy_sql_starts_with(e.sql, "SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::count_selects_with_limit_1_after_write_on(
  self : CompSqlSpyDriver,
  table_name : String,
) -> Int32 {
  let start = self.last_write_index_on(table_name) + 1
  let mut n = 0
  for i = start; i < self.entries.length(); i = i + 1 {
    let e = self.entries[i]
    let up = spy_ascii_upper(e.sql.trim().to_owned())
    if up.has_prefix("SELECT ") &&
      spy_sql_targets_quoted_table(e.sql, table_name) &&
      up.contains("LIMIT 1") {
      n = n + 1
    }
  }
  n
}

///|
fn CompSqlSpyDriver::dump_sql(self : CompSqlSpyDriver) -> String {
  let lines : Array[String] = []
  for i = 0; i < self.entries.length(); i = i + 1 {
    let e = self.entries[i]
    let tag = if e.in_tx { "[tx]" } else { "[db]" }
    lines.push(i.to_string() + " " + tag + " " + e.sql)
  }
  lines.join("\n")
}

///|
async test "v2 CompSqlSpyDriver: intercepts and counts SELECT/LIMIT 1/INSERT/UPDATE/DELETE/FOR UPDATE/FOR SHARE" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let spy = CompSqlSpyDriver::new(raw)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let _ = drv.execute(
    "CREATE TABLE \"SpyItem\" (\"id\" TEXT PRIMARY KEY, \"val\" INTEGER)",
    [],
  )
  spy.reset()
  let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
    let _ = tx.execute(
      "INSERT INTO \"SpyItem\" (\"id\", \"val\") VALUES (?, ?)",
      [@driver.SqlValue::Text("1"), @driver.SqlValue::Int(10L)],
    )
    let _ = tx.query(
      "SELECT * FROM \"SpyItem\" ORDER BY \"val\" DESC LIMIT 1",
      [],
    )
    let _ = tx.execute(
      "UPDATE \"SpyItem\" SET \"val\" = COALESCE(\"val\", 0) + ? WHERE \"id\" = ?",
      [@driver.SqlValue::Int(5L), @driver.SqlValue::Text("1")],
    )
    let _ = tx.execute("DELETE FROM \"SpyItem\" WHERE \"id\" = ?", [
      @driver.SqlValue::Text("1"),
    ])
  })
  assert_eq(spy.count_inserts_on("SpyItem"), 1)
  assert_eq(spy.count_selects_on("SpyItem"), 1)
  assert_eq(spy.count_selects_with_limit_1_on("SpyItem"), 1)
  assert_eq(spy.count_updates_on("SpyItem"), 1)
  assert_eq(spy.count_atomic_delta_updates_on("SpyItem"), 1)
  assert_eq(spy.count_deletes_on("SpyItem"), 1)
  assert_eq(spy.count_for_update_on("SpyItem"), 0)
  assert_eq(spy.count_for_share_on("SpyItem"), 0)
  // Verify classifier on synthetic FOR UPDATE / FOR SHARE entries
  spy.entries.push({
    sql: "SELECT \"id\" FROM \"SpyItem\" WHERE \"id\" = $1 FOR UPDATE",
    in_tx: true,
  })
  spy.entries.push({
    sql: "SELECT \"id\" FROM \"SpyItem\" WHERE \"id\" = $1 FOR SHARE",
    in_tx: true,
  })
  assert_eq(spy.count_for_update_on("SpyItem"), 1)
  assert_eq(spy.count_for_share_on("SpyItem"), 1)
  drv.close()
}
