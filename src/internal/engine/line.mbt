///|
/// The connection of a transaction, for one statement at a time. Something the application has begun
/// and not waited for may still be asking when the transaction ends: that is let finish first, for a
/// connection must not be put away under a statement, and nothing is asked after the end.
priv struct Line {
  tx : &@driver.TransactionConn
  turn : @async.Mutex
  whose : Whose_turn
  mut over : Bool
}

///|
fn Line::over(tx : &@driver.TransactionConn, whose : Whose_turn) -> Line {
  { tx, turn: @async.Mutex(), whose, over: false, }
}

///|
/// Returns when no statement is under way. None is taken from then on.
async fn Line::end(self : Line) -> Unit {
  self.over = true
  @async.protect_from_cancel(async fn() {
    self.turn.acquire()
    self.turn.release()
  })
}

///|
async fn[T] Line::asks(
  self : Line,
  f : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  self.turn.acquire()
  defer self.turn.release()
  if self.over {
    raise TransactionCapability("the transaction is over")
  }
  f()
}

///|
impl @driver.TransactionConn for Line with fn tx_id(self) {
  self.tx.tx_id()
}

///|
impl @driver.TransactionConn for Line with fn isolation(self) {
  self.tx.isolation()
}

///|
impl @driver.TransactionConn for Line with fn dialect(self) {
  self.tx.dialect()
}

///|
impl @driver.TransactionConn for Line with fn query(self, sql, values) {
  self.whose.sends(sql, values.length())
  self.asks(() => self.tx.query(sql, values))
}

///|
impl @driver.TransactionConn for Line with fn execute(self, sql, values) {
  self.whose.sends(sql, values.length())
  self.asks(() => self.tx.execute(sql, values))
}

///|
impl @driver.TransactionConn for Line with fn savepoint(self, name) {
  self.asks(() => self.tx.savepoint(name))
}

///|
impl @driver.TransactionConn for Line with fn release_savepoint(self, name) {
  self.asks(() => self.tx.release_savepoint(name))
}

///|
impl @driver.TransactionConn for Line with fn rollback_to_savepoint(self, name) {
  self.asks(() => self.tx.rollback_to_savepoint(name))
}
