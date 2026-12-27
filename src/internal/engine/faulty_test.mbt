// A database that fails, or stands still, at the statement a test chooses.

///|
priv struct Faulty {
  under : &@driver.DatabaseDriver
  /// Called before and after every statement of a transaction, its beginning and its end.
  mut at : async (Moment) -> Unit
  /// How many rows the statements of its transactions have brought.
  mut came : Int32
  /// The transactions that are open, by their number.
  open : Map[Int64, &@driver.TransactionConn]
}

///|
priv enum Moment {
  Before(String)
  After(String)
}

///|
fn Faulty::over(under : &@driver.DatabaseDriver) -> Faulty {
  { under, at: _ => (), came: 0, open: Map([]), }
}

///|
async fn[T] Faulty::through(
  self : Faulty,
  what : String,
  f : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  let mark = async fn(moment : Moment) -> Unit raise @driver.DriverError {
    (self.at)(moment) catch {
      @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
        raise RetryableConflict(sqlstate~, message~)
      @driver.DriverError::ConnectionFailed(why) => raise ConnectionFailed(why)
      @driver.DriverError::QueryFailed(message~, sqlstate~) =>
        raise QueryFailed(message~, sqlstate~)
      _ => raise ConnectionFailed("a test has cut it off")
    }
  }
  mark(Before(what))
  let done = f()
  mark(After(what))
  done
}

///|
priv struct FaultyTx {
  driver : Faulty
  under : &@driver.TransactionConn
}

///|
impl @driver.DatabaseDriver for Faulty with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.DatabaseDriver for Faulty with fn capabilities(self) {
  self.under.capabilities()
}

///|
impl @driver.DatabaseDriver for Faulty with fn query(self, sql, values) {
  self.under.query(sql, values)
}

///|
impl @driver.DatabaseDriver for Faulty with fn execute(self, sql, values) {
  self.under.execute(sql, values)
}

///|
impl @driver.DatabaseDriver for Faulty with fn begin_transaction(self, level) {
  let under = self.under.begin_transaction(level)
  self.open[under.tx_id()] = under
  FaultyTx::{ driver: self, under, }
}

///|
impl @driver.DatabaseDriver for Faulty with fn commit(self, tx) {
  guard self.open.get(tx.tx_id()) is Some(under) else {
    raise ConnectionFailed("it is not open")
  }
  self.through("COMMIT", () => self.under.commit(under))
  self.open.remove(tx.tx_id())
}

///|
impl @driver.DatabaseDriver for Faulty with fn rollback(self, tx) {
  if self.open.get(tx.tx_id()) is Some(under) {
    self.open.remove(tx.tx_id())
    self.under.rollback(under)
  }
}

///|
impl @driver.DatabaseDriver for Faulty with fn close(self) {
  self.under.close()
}

///|
impl @driver.TransactionConn for FaultyTx with fn tx_id(self) {
  self.under.tx_id()
}

///|
impl @driver.TransactionConn for FaultyTx with fn isolation(self) {
  self.under.isolation()
}

///|
impl @driver.TransactionConn for FaultyTx with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.TransactionConn for FaultyTx with fn query(self, sql, values) {
  let rows = self.driver.through(sql, () => self.under.query(sql, values))
  self.driver.came += rows.length()
  rows
}

///|
impl @driver.TransactionConn for FaultyTx with fn execute(self, sql, values) {
  self.driver.through(sql, () => self.under.execute(sql, values))
}

///|
impl @driver.TransactionConn for FaultyTx with fn savepoint(self, name) {
  self.under.savepoint(name)
}

///|
impl @driver.TransactionConn for FaultyTx with fn release_savepoint(self, name) {
  self.under.release_savepoint(name)
}

///|
impl @driver.TransactionConn for FaultyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.under.rollback_to_savepoint(name)
}

///|
/// Large objects, kept in memory.
priv struct Shelf(Map[String, Bytes])

///|
impl @run.BlobStore for Shelf with fn put(self, key, body) {
  self.0[key] = body
}

///|
impl @run.BlobStore for Shelf with fn get(self, key) {
  self.0.get(key)
}

///|
impl @run.BlobStore for Shelf with fn delete(self, key) {
  self.0.remove(key)
}

///|
/// The application over such a database, with the people of the example in it.
async fn over(
  driver : Faulty,
  program : @plan.Program,
  codes : @code.Codes,
  post_commit~ : Array[(String, async (@code.Told) -> Unit)] = [],
  clock~ : () -> Int64 = () => 1_750_000_000_000L,
  both_ways~ : Bool = true,
) -> @engine.Engine {
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    program,
    clock~,
    blobs=Some(Shelf(Map([]))),
    settings=Map([]),
    digest_keys=Map::from_iter(
      program.digest_keys.iter().map(k => (k, b"the key \{k}")),
    ),
    in_test=true,
  )
  let engine = @engine.Engine::open(
    env,
    codes,
    post_commit~,
    take_back=false,
    connection_within=2_000,
    both_ways~,
    table=@meet.judged(env.program).table,
  )
  for row in people {
    let (entity, id, cells) = row
    if program.entity(entity) is Some(_) {
      @engine.seed(engine, { entity, id, }, cells)
    }
  }
  engine
}

///|
async fn rows(engine : @engine.Engine, entity : String) -> Array[@plan.Stored] {
  let rows = engine.env.driver
    .query(
      "SELECT \{engine.tables.columns(entity, "t")} FROM \{@names.table(entity)} t",
      [],
    )
    .map(row => engine.tables.read(entity, row))
  rows.sort_by((a, b) => if a.key.before(b.key) { -1 } else { 1 })
  rows
}
