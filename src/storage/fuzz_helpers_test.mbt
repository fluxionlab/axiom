///|
priv struct FuzzRng {
  mut state : UInt32
}

///|
fn FuzzRng::new(seed : Int32) -> FuzzRng {
  let u = seed.reinterpret_as_uint()
  // Mix seed with golden-ratio constant to spread sequential seeds 1, 2, 3...
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn FuzzRng::next_u32(self : FuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn FuzzRng::next_int(self : FuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn FuzzRng::chance(
  self : FuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] FuzzRng::pick(self : FuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn fuzz_seed_count() -> Int32 {
  match @driver.get_env("AXIOM_FUZZ_SEEDS") {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        return 40
      }
      let mut acc = 0
      let mut ok = true
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
        } else {
          ok = false
          break
        }
      }
      if ok && acc > 0 {
        acc
      } else {
        40
      }
    }
    None => 40
  }
}

///|
async fn fuzz_reset_pg_public_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
fn fuzz_sort_strings(xs : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in xs {
    out.push(x)
  }
  out.sort()
  out
}

///|
fn fuzz_join_strings(xs : Array[String]) -> String {
  "[" + xs.join(", ") + "]"
}

///|
fn fuzz_sql_value_str(v : @driver.SqlValue) -> String {
  match v {
    @driver.SqlValue::Null => "NULL"
    @driver.SqlValue::Int(i) => i.to_string()
    @driver.SqlValue::Float(f) => f.to_string()
    @driver.SqlValue::Decimal(d) => "dec(" + d.to_string() + ")"
    @driver.SqlValue::Text(s) => "\"" + s + "\""
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    @driver.SqlValue::Bytes(b) => "bytes(" + b.length().to_string() + ")"
  }
}

///|
fn fuzz_sql_value_eq(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => true
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x == y
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x == y
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) => x == y
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => x == y
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x == y
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => x == y
    _ => false
  }
}

///|
fn fuzz_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid hardcoded decimal literal in fuzz test: " + s)
  }
}

///|
fn fuzz_dec_pool() -> Array[String] {
  [
    "-100.000000", "-12.500000", "-0.000001", "0.000000", "0.000001", "9.500000",
    "10.000000", "99.999999", "100.000001",
  ]
}

///|
fn fuzz_dec_delta_pool() -> Array[String] {
  ["-15.250000", "-0.500001", "0.000000", "0.500001", "10.000000", "25.750000"]
}

///|
fn fuzz_pick_decimal(rng : FuzzRng, allow_null : Bool) -> @driver.SqlValue {
  if allow_null && rng.chance(1, 5) {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Decimal(fuzz_dec(rng.pick(fuzz_dec_pool())))
  }
}

///|
fn fuzz_cmp_decimal_lex(
  a : @core.DecimalValue,
  b : @core.DecimalValue,
) -> Int32 {
  let sa = a.to_string()
  let sb = b.to_string()
  if sa < sb {
    -1
  } else if sa > sb {
    1
  } else {
    0
  }
}

///|
priv struct FuzzSqlSpyEntry {
  kind : String
  sql : String
  rows_returned : Int32
}

///|
priv struct FuzzSqlSpyLog {
  entries : Array[FuzzSqlSpyEntry]
}

///|
fn FuzzSqlSpyLog::new() -> FuzzSqlSpyLog {
  { entries: [], }
}

///|
fn FuzzSqlSpyLog::clear(self : FuzzSqlSpyLog) -> Unit {
  self.entries.clear()
}

///|
fn fuzz_classify_sql_kind(sql : String) -> String {
  let trimmed = sql.trim().to_owned()
  if trimmed.has_prefix("SELECT") || trimmed.has_prefix("WITH") {
    "SELECT"
  } else if trimmed.has_prefix("UPDATE") {
    "UPDATE"
  } else if trimmed.has_prefix("INSERT") {
    "INSERT"
  } else if trimmed.has_prefix("DELETE") {
    "DELETE"
  } else {
    "OTHER"
  }
}

///|
fn FuzzSqlSpyLog::record(
  self : FuzzSqlSpyLog,
  sql : String,
  rows_returned : Int32,
) -> Unit {
  self.entries.push({ kind: fuzz_classify_sql_kind(sql), sql, rows_returned, })
}

///|
fn FuzzSqlSpyLog::count_kind(self : FuzzSqlSpyLog, kind : String) -> Int32 {
  let mut c = 0
  for e in self.entries {
    if e.kind == kind {
      c = c + 1
    }
  }
  c
}

///|
fn FuzzSqlSpyLog::max_select_rows(self : FuzzSqlSpyLog) -> Int32 {
  let mut mx = 0
  for e in self.entries {
    if e.kind == "SELECT" && e.rows_returned > mx {
      mx = e.rows_returned
    }
  }
  mx
}

///|
fn FuzzSqlSpyLog::has_select_containing(
  self : FuzzSqlSpyLog,
  needle : String,
) -> Bool {
  for e in self.entries {
    if e.kind == "SELECT" && e.sql.contains(needle) {
      return true
    }
  }
  false
}

///|
priv struct FuzzSqlSpyTx {
  inner : &@driver.TransactionConn
  log : FuzzSqlSpyLog
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for FuzzSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
priv struct FuzzSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  log : FuzzSqlSpyLog
}

///|
fn FuzzSqlSpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> (&@driver.DatabaseDriver, FuzzSqlSpyLog) {
  let log = FuzzSqlSpyLog::new()
  let d : FuzzSqlSpyDriver = { inner, log, }
  (d, log)
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn query(
  self,
  sql,
  params,
) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  ({ inner: inner_tx, log: self.log, } : FuzzSqlSpyTx)
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for FuzzSqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}
