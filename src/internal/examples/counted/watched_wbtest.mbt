// A database that writes down every statement it is sent, the beginning and the end of a transaction and the
// savepoints among them: each is one trip to the database.

///|
/// What a statement is for.
#derive(Eq, @debug.Debug)
priv enum Kind {
  /// The beginning and the end of a transaction, savepoints, and what is set for one.
  Frame
  /// An id is drawn, and nothing else.
  Draw
  Lock
  Read
  Write
  /// The row that tells what was done, and that it was: the dispatch, its key.
  Record
}

///|
fn Kind::name(self : Kind) -> String {
  match self {
    Frame => "frame"
    Draw => "draw"
    Lock => "lock"
    Read => "read"
    Write => "write"
    Record => "record"
  }
}

///|
let all_kinds : Array[Kind] = [Frame, Draw, Lock, Read, Write, Record]

///|
fn kind_of(sql : String) -> Kind {
  let sql = sql.trim().to_owned()
  let starts = (words : Array[String]) => {
    words.iter().any(w => sql.has_prefix(w))
  }
  if starts([
      "BEGIN", "COMMIT", "ROLLBACK", "SAVEPOINT", "RELEASE", "SET ", "SELECT set_config",
    ]) {
    Frame
  } else if starts(["SELECT nextval"]) ||
    (sql.contains("_axiom_id_seq") && !starts(["INSERT INTO \"_Inter"])) {
    Draw
  } else if starts(["INSERT INTO"]) &&
    ["_InteractionEvent_", "_Event_", "_DispatchIdempotency_"]
    .iter()
    .any(t => sql.has_prefix("INSERT INTO \"\{t}\"")) {
    Record
  } else if sql.contains("INSERT INTO") ||
    starts(["UPDATE", "DELETE"]) ||
    sql.contains(" UPDATE \"") ||
    sql.contains("DELETE FROM") {
    Write
  } else if ["pg_advisory_xact_lock", "pg_try_advisory_xact_lock"]
    .iter()
    .any(w => sql.contains(w)) ||
    ["FOR UPDATE", "FOR NO KEY UPDATE", "FOR SHARE", "FOR KEY SHARE"]
    .iter()
    .any(w => sql.contains(w)) {
    Lock
  } else {
    Read
  }
}

///|
priv struct Sent {
  /// The transaction it was sent in, by its number; 0: in none.
  tx : Int32
  sql : String
  /// How many values were sent with it.
  values : Int32
}

///|
priv struct Watched {
  under : &@driver.DatabaseDriver
  sent : Array[Sent]
  /// Every statement there was, watched or not.
  paths : @bench.Paths
  mut watching : Bool
  mut last : Int32
  /// The transactions that are open: the number each has here, and what lies under it.
  open : Map[Int64, (Int32, &@driver.TransactionConn)]
  /// How often the database gave up a wait for a lock. The engine tells of it as of a lock that is not to be had at once.
  mut waited_too_long : Int32
}

///|
fn Watched::over(under : &@driver.DatabaseDriver) -> Watched {
  {
    under,
    sent: [],
    paths: @bench.Paths::new(),
    watching: false,
    last: 0,
    open: Map([]),
    waited_too_long: 0,
  }
}

///|
fn Watched::note(
  self : Watched,
  tx : Int32,
  sql : String,
  values~ : Int32 = 0,
) -> Unit {
  self.paths.sent(sql, values)
  if self.watching {
    self.sent.push({ tx, sql, values, })
  }
}

///|
fn[T] Watched::went_wrong(
  self : Watched,
  error : @driver.DriverError,
) -> T raise @driver.DriverError {
  if error is RetryableConflict(sqlstate=Some("55P03"), ..) {
    self.waited_too_long += 1
  }
  raise error
}

///|
/// What is sent while this is done.
async fn Watched::during(self : Watched, f : async () -> Unit) -> Array[Sent] {
  self.sent.clear()
  self.watching = true
  defer {
    self.watching = false
  }
  f()
  self.sent.copy()
}

///|
impl @driver.DatabaseDriver for Watched with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.DatabaseDriver for Watched with fn capabilities(self) {
  self.under.capabilities()
}

///|
impl @driver.DatabaseDriver for Watched with fn query(self, sql, values) {
  self.note(0, sql, values=values.length())
  self.under.query(sql, values)
}

///|
impl @driver.DatabaseDriver for Watched with fn execute(self, sql, values) {
  self.note(0, sql, values=values.length())
  self.under.execute(sql, values)
}

///|
impl @driver.DatabaseDriver for Watched with fn begin_transaction(self, level) {
  self.last += 1
  let nr = self.last
  self.note(nr, "BEGIN")
  let under = self.under.begin_transaction(level)
  self.open[under.tx_id()] = (nr, under)
  WatchedTx::{ driver: self, under, nr, }
}

///|
impl @driver.DatabaseDriver for Watched with fn commit(self, tx) {
  guard self.open.get(tx.tx_id()) is Some((nr, under)) else {
    raise ConnectionFailed("it is not open")
  }
  self.open.remove(tx.tx_id())
  self.note(nr, "COMMIT")
  self.under.commit(under)
}

///|
impl @driver.DatabaseDriver for Watched with fn rollback(self, tx) {
  if self.open.get(tx.tx_id()) is Some((nr, under)) {
    self.open.remove(tx.tx_id())
    self.note(nr, "ROLLBACK")
    self.under.rollback(under)
  }
}

///|
impl @driver.DatabaseDriver for Watched with fn close(self) {
  self.under.close()
}

///|
priv struct WatchedTx {
  driver : Watched
  under : &@driver.TransactionConn
  nr : Int32
}

///|
impl @driver.TransactionConn for WatchedTx with fn tx_id(self) {
  self.under.tx_id()
}

///|
impl @driver.TransactionConn for WatchedTx with fn isolation(self) {
  self.under.isolation()
}

///|
impl @driver.TransactionConn for WatchedTx with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.TransactionConn for WatchedTx with fn query(self, sql, values) {
  self.driver.note(self.nr, sql, values=values.length())
  self.under.query(sql, values) catch {
    error => self.driver.went_wrong(error)
  }
}

///|
impl @driver.TransactionConn for WatchedTx with fn execute(self, sql, values) {
  self.driver.note(self.nr, sql, values=values.length())
  self.under.execute(sql, values) catch {
    error => self.driver.went_wrong(error)
  }
}

///|
impl @driver.TransactionConn for WatchedTx with fn savepoint(self, name) {
  self.driver.note(self.nr, "SAVEPOINT \{name}")
  self.under.savepoint(name)
}

///|
impl @driver.TransactionConn for WatchedTx with fn release_savepoint(self, name) {
  self.driver.note(self.nr, "RELEASE SAVEPOINT \{name}")
  self.under.release_savepoint(name)
}

///|
impl @driver.TransactionConn for WatchedTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.driver.note(self.nr, "ROLLBACK TO SAVEPOINT \{name}")
  self.under.rollback_to_savepoint(name)
}

///|
/// How many there are of each kind, in the order of `all_kinds`.
fn by_kind(sent : Array[Sent]) -> Array[Int32] {
  all_kinds.map(k => sent.iter().filter(s => kind_of(s.sql) == k).count())
}
