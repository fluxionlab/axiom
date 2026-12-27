// A database that lets something be done before each statement of a transaction is sent.

///|
priv struct Told {
  under : &@driver.DatabaseDriver
  /// Every statement of a transaction, in the order they were sent, since it was last emptied.
  sent : Array[String]
  mut before : (async (Int32, String) -> Unit)?
  /// Each time the database gave up a wait, or found that two wait for each other.
  gave_up : Array[String]
  /// How often a row that is not in its order was held by another. That is asked without waiting, and the dispatch
  /// begins again.
  mut gave_way : Int32
  /// The transactions that are open, by their number.
  open : Map[Int64, &@driver.TransactionConn]
}

///|
fn Told::over(under : &@driver.DatabaseDriver) -> Told {
  { under, sent: [], before: None, gave_up: [], gave_way: 0, open: Map([]), }
}

///|
/// What goes wrong for others is said by whoever does it, and is not taken for something this one does wrong.
async fn Told::comes_to(self : Told, sql : String) -> Unit noraise {
  let at = self.sent.length()
  self.sent.push(sql)
  if self.before is Some(before) {
    before(at, sql) catch {
      _ => ()
    }
  }
}

///|
fn[T] Told::went_wrong(
  self : Told,
  error : @driver.DriverError,
  sql : String,
  since : Int64,
) -> T raise @driver.DriverError {
  if error is RetryableConflict(sqlstate~, ..) {
    // A wait is given up after five seconds: what is said long before has not waited.
    if sqlstate is Some("55P03") &&
      sql.contains(" NOWAIT") &&
      @async.now() - since < 4000L {
      self.gave_way += 1
    } else {
      self.gave_up.push(sqlstate.unwrap_or("no code"))
    }
  }
  raise error
}

///|
impl @driver.DatabaseDriver for Told with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.DatabaseDriver for Told with fn capabilities(self) {
  self.under.capabilities()
}

///|
impl @driver.DatabaseDriver for Told with fn query(self, sql, values) {
  self.under.query(sql, values)
}

///|
impl @driver.DatabaseDriver for Told with fn execute(self, sql, values) {
  self.under.execute(sql, values)
}

///|
impl @driver.DatabaseDriver for Told with fn begin_transaction(self, level) {
  let under = self.under.begin_transaction(level)
  self.open[under.tx_id()] = under
  ToldTx::{ driver: self, under, }
}

///|
impl @driver.DatabaseDriver for Told with fn commit(self, tx) {
  guard self.open.get(tx.tx_id()) is Some(under) else {
    raise ConnectionFailed("it is not open")
  }
  self.open.remove(tx.tx_id())
  self.comes_to("COMMIT")
  self.under.commit(under)
}

///|
impl @driver.DatabaseDriver for Told with fn rollback(self, tx) {
  if self.open.get(tx.tx_id()) is Some(under) {
    self.open.remove(tx.tx_id())
    self.under.rollback(under)
  }
}

///|
impl @driver.DatabaseDriver for Told with fn close(self) {
  self.under.close()
}

///|
priv struct ToldTx {
  driver : Told
  under : &@driver.TransactionConn
}

///|
impl @driver.TransactionConn for ToldTx with fn tx_id(self) {
  self.under.tx_id()
}

///|
impl @driver.TransactionConn for ToldTx with fn isolation(self) {
  self.under.isolation()
}

///|
impl @driver.TransactionConn for ToldTx with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.TransactionConn for ToldTx with fn query(self, sql, values) {
  self.driver.comes_to(sql)
  let since = @async.now()
  self.under.query(sql, values) catch {
    error => self.driver.went_wrong(error, sql, since)
  }
}

///|
impl @driver.TransactionConn for ToldTx with fn execute(self, sql, values) {
  self.driver.comes_to(sql)
  let since = @async.now()
  self.under.execute(sql, values) catch {
    error => self.driver.went_wrong(error, sql, since)
  }
}

///|
impl @driver.TransactionConn for ToldTx with fn savepoint(self, name) {
  self.under.savepoint(name)
}

///|
impl @driver.TransactionConn for ToldTx with fn release_savepoint(self, name) {
  self.under.release_savepoint(name)
}

///|
impl @driver.TransactionConn for ToldTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.under.rollback_to_savepoint(name)
}
