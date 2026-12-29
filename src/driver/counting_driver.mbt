///|
/// Immutable snapshot of SQL execution metrics collected by `CountingDriver`.
#derive(Eq, Debug)
pub(all) struct SqlCountSnapshot {
  tx_attempts : Int32
  committed_tx : Int32
  rolled_back_tx : Int32
  sql_count : Int32
  max_bound_params_per_stmt : Int32
  total_bound_params : Int32
  normalized_sql_templates : ReadOnlyArray[String]
}

///|
/// Normalizes a SQL statement template by collapsing runs of ASCII whitespace
/// outside single-quoted string literals and trimming leading/trailing spaces.
/// Preserves parameter placeholders (`$1`, `$2`, ...) and SQL keywords intact so
/// dynamic parameter-list expansion (e.g. `IN ($1..$1000)`) remains distinguishable.
pub fn normalize_sql_template(sql : String) -> String {
  let out = StringBuilder()
  let chars = sql.to_array()
  let mut in_single_quote = false
  let mut pending_space = false
  let mut wrote_any = false
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if in_single_quote {
      out.write_char(c)
      wrote_any = true
      if c == '\'' {
        if i + 1 < chars.length() && chars[i + 1] == '\'' {
          out.write_char('\'')
          i = i + 2
          continue
        } else {
          in_single_quote = false
        }
      }
    } else if c == '\'' {
      if pending_space && wrote_any {
        out.write_char(' ')
      }
      pending_space = false
      out.write_char(c)
      wrote_any = true
      in_single_quote = true
    } else if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      pending_space = true
    } else {
      if pending_space && wrote_any {
        out.write_char(' ')
      }
      pending_space = false
      out.write_char(c)
      wrote_any = true
    }
    i = i + 1
  }
  out.to_string()
}

///|
/// Flat mutable metric accumulator shared between `CountingDriver` and `CountingTxConn`
/// (holds no references back to drivers or connections, preserving Perceus zero-cycle hygiene).
priv struct CountingStats {
  mut tx_attempts : Int32
  mut committed_tx : Int32
  mut rolled_back_tx : Int32
  mut sql_count : Int32
  mut max_bound_params_per_stmt : Int32
  mut total_bound_params : Int32
  normalized_sql_templates : Array[String]
}

///|
fn CountingStats::record_stmt(
  self : CountingStats,
  sql : String,
  params : Array[SqlValue],
) -> Unit {
  self.sql_count = self.sql_count + 1
  let n = params.length()
  if n > self.max_bound_params_per_stmt {
    self.max_bound_params_per_stmt = n
  }
  self.total_bound_params = self.total_bound_params + n
  self.normalized_sql_templates.push(normalize_sql_template(sql))
}

///|
/// Transparent `DatabaseDriver` instrumentation wrapper that counts transaction attempts,
/// commits, rollbacks, executed SQL statements, bound parameter counts, and normalized
/// SQL templates without altering underlying driver semantics.
pub struct CountingDriver {
  priv inner : &DatabaseDriver
  priv stats : CountingStats
  priv active_txs : Map[Int64, &TransactionConn]
}

///|
priv struct CountingTxConn {
  inner : &TransactionConn
  stats : CountingStats
}

///|
pub fn CountingDriver::new(inner : &DatabaseDriver) -> CountingDriver {
  {
    inner,
    stats: {
      tx_attempts: 0,
      committed_tx: 0,
      rolled_back_tx: 0,
      sql_count: 0,
      max_bound_params_per_stmt: 0,
      total_bound_params: 0,
      normalized_sql_templates: [],
    },
    active_txs: {},
  }
}

///|
pub fn CountingDriver::reset(self : CountingDriver) -> Unit {
  self.stats.tx_attempts = 0
  self.stats.committed_tx = 0
  self.stats.rolled_back_tx = 0
  self.stats.sql_count = 0
  self.stats.max_bound_params_per_stmt = 0
  self.stats.total_bound_params = 0
  self.stats.normalized_sql_templates.clear()
}

///|
pub fn CountingDriver::tx_attempts(self : CountingDriver) -> Int32 {
  self.stats.tx_attempts
}

///|
pub fn CountingDriver::committed_tx(self : CountingDriver) -> Int32 {
  self.stats.committed_tx
}

///|
pub fn CountingDriver::rolled_back_tx(self : CountingDriver) -> Int32 {
  self.stats.rolled_back_tx
}

///|
pub fn CountingDriver::sql_count(self : CountingDriver) -> Int32 {
  self.stats.sql_count
}

///|
pub fn CountingDriver::max_bound_params_per_stmt(
  self : CountingDriver,
) -> Int32 {
  self.stats.max_bound_params_per_stmt
}

///|
pub fn CountingDriver::total_bound_params(self : CountingDriver) -> Int32 {
  self.stats.total_bound_params
}

///|
pub fn CountingDriver::normalized_sql_templates(
  self : CountingDriver,
) -> ReadOnlyArray[String] {
  ReadOnlyArray::from_array(self.stats.normalized_sql_templates)
}

///|
pub fn CountingDriver::snapshot(self : CountingDriver) -> SqlCountSnapshot {
  {
    tx_attempts: self.stats.tx_attempts,
    committed_tx: self.stats.committed_tx,
    rolled_back_tx: self.stats.rolled_back_tx,
    sql_count: self.stats.sql_count,
    max_bound_params_per_stmt: self.stats.max_bound_params_per_stmt,
    total_bound_params: self.stats.total_bound_params,
    normalized_sql_templates: ReadOnlyArray::from_array(
      self.stats.normalized_sql_templates,
    ),
  }
}

///|
impl TransactionConn for CountingTxConn with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl TransactionConn for CountingTxConn with fn isolation(self) {
  self.inner.isolation()
}

///|
impl TransactionConn for CountingTxConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl TransactionConn for CountingTxConn with fn query(self, sql, params) {
  self.stats.record_stmt(sql, params)
  self.inner.query(sql, params)
}

///|
impl TransactionConn for CountingTxConn with fn execute(self, sql, params) {
  self.stats.record_stmt(sql, params)
  self.inner.execute(sql, params)
}

///|
impl TransactionConn for CountingTxConn with fn savepoint(self, name) {
  self.inner.savepoint(name)
  self.stats.record_stmt("SAVEPOINT " + name, [])
}

///|
impl TransactionConn for CountingTxConn with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
  self.stats.record_stmt("RELEASE SAVEPOINT " + name, [])
}

///|
impl TransactionConn for CountingTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
  self.stats.record_stmt("ROLLBACK TO SAVEPOINT " + name, [])
}

///|
impl TransactionConn for CountingTxConn with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
pub impl DatabaseDriver for CountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
pub impl DatabaseDriver for CountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
pub impl DatabaseDriver for CountingDriver with fn query(self, sql, params) {
  self.stats.record_stmt(sql, params)
  self.inner.query(sql, params)
}

///|
pub impl DatabaseDriver for CountingDriver with fn execute(self, sql, params) {
  self.stats.record_stmt(sql, params)
  self.inner.execute(sql, params)
}

///|
pub impl DatabaseDriver for CountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.stats.tx_attempts = self.stats.tx_attempts + 1
  let inner_tx = self.inner.begin_transaction(isolation)
  self.active_txs.set(inner_tx.tx_id(), inner_tx)
  CountingTxConn::{ inner: inner_tx, stats: self.stats, }
}

///|
pub impl DatabaseDriver for CountingDriver with fn commit(self, tx) {
  let tid = tx.tx_id()
  let target = match self.active_txs.get(tid) {
    Some(inner_tx) => {
      self.active_txs.remove(tid)
      inner_tx
    }
    None => tx
  }
  self.inner.commit(target)
  self.stats.committed_tx = self.stats.committed_tx + 1
}

///|
pub impl DatabaseDriver for CountingDriver with fn rollback(self, tx) {
  let tid = tx.tx_id()
  let target = match self.active_txs.get(tid) {
    Some(inner_tx) => {
      self.active_txs.remove(tid)
      inner_tx
    }
    None => tx
  }
  self.inner.rollback(target)
  self.stats.rolled_back_tx = self.stats.rolled_back_tx + 1
}

///|
pub impl DatabaseDriver for CountingDriver with fn close(self) {
  self.active_txs.clear()
  self.inner.close()
}

///|
pub impl DatabaseDriver for CountingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}
