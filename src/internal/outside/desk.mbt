///|
/// What this package uses of the engine. It is handed over apart from it, so that a test can put
/// something else in the place of the dispatch.
priv struct Desk {
  cap : @kernel.Cap
  driver : &@driver.DatabaseDriver
  program : @plan.Program
  tables : @land.Tables
  clock : () -> Int64
  new_id : () -> String
  settings : Map[String, @plan.Value]
  digest : (String, String) -> String raise @run.Stop
  /// `Outdated` where another version of the application has the database.
  current : async (&@driver.TransactionConn) -> Unit
  /// The outer layer: a transaction of its own, begun again where it has to.
  dispatch : async (@run.Cause) -> @run.Outcome
  /// Raises unless he is one of them and still counts.
  admit : async (@plan.WhoPlan, @plan.ByPlan) -> Unit
  /// Whoever works through what there is to do does one thing at a time. None for whoever only wants his
  /// own done.
  line : Line?
}

///|
/// All that comes from outside is done in one order. Were several of one process at it, each would go for
/// the same thing, the earliest, and all but one of them for nothing.
priv struct Line {
  turn : @async.Mutex
  /// What somebody of this process has in hand and waits for its turn with, and what came of it where another
  /// has done it meanwhile, as it was the earliest.
  waiting : Map[String, Heard?]
}

///|
fn Line::new() -> Line {
  { turn: @async.Mutex(), waiting: Map([]), }
}

///|
fn desk_of(engine : @engine.Engine) -> Desk {
  let env = engine.env
  {
    cap: env.cap,
    driver: env.driver,
    program: env.program,
    tables: engine.tables,
    clock: env.clock,
    new_id: env.new_id,
    settings: env.settings,
    digest: (key, text) => env.digest(key, text),
    current: tx => engine.tables.still_current(env, tx),
    dispatch: cause => @engine.dispatch(engine, cause),
    admit: (who, by) => {
      @driver.with_transaction(env.cap, env.driver, tx => {
        @read.admit(tx, env, engine.tables, by, who, now=(env.clock)())
      })
    },
    line: None,
  }
}

///|
/// Does it when nobody else of this process is at something.
async fn[T] Desk::one_at_a_time(
  self : Desk,
  f : async () -> T raise @run.Stop,
) -> T raise @run.Stop {
  guard self.line is Some(line) else { return f() }
  line.turn.acquire()
  defer line.turn.release()
  if @async.is_being_cancelled() {
    raise Broken("stopped")
  }
  f()
}

///|
/// How often a transaction that somebody stood in the way of is begun anew.
const Attempts : Int32 = 15

///|
/// A transaction of this package's own, never one in which something is dispatched. A process whose
/// version has been replaced writes nothing any more, so that it neither counts nor concludes what
/// the new one is to do.
async fn[T] Desk::within(
  self : Desk,
  f : async (&@driver.TransactionConn) -> T,
) -> T raise @run.Stop {
  self.of_any_version(async fn(tx) {
    (self.current)(tx)
    f(tx)
  })
}

///|
/// The same for what is only written down: that is right whoever does it.
async fn[T] Desk::of_any_version(
  self : Desk,
  f : async (&@driver.TransactionConn) -> T,
) -> T raise @run.Stop {
  for left = Attempts - 1; ; left = left - 1 {
    return @driver.with_transaction(self.cap, self.driver, f) catch {
      err =>
        match self.stop(err) {
          Again(_) if left > 0 && !@async.is_being_cancelled() => continue
          Again(why) => raise Again(why)
          stop => raise stop
        }
    }
  }
}

///|
/// Raises where the version that counts, as the database tells it, is not this one.
fn Desk::ours(self : Desk, found : @driver.SqlValue?) -> Unit raise @run.Stop {
  match found {
    Some(Text(now)) => if now != self.program.fingerprint { raise Outdated }
    _ =>
      raise Broken(
        "the database does not tell which version of the application it is for",
      )
  }
}

///|
/// Asks without a transaction: only whether there is something to do, or for what nothing hangs on.
async fn Desk::glance(
  self : Desk,
  sql : String,
  sent : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise @run.Stop {
  self.driver.query(sql, sent) catch {
    err => raise self.stop(err)
  }
}

///|
/// Writes with one statement by itself, and gives what it returns: nothing where nothing was written. As in
/// `within`, a version that has been replaced writes nothing. It is the row of the version that is held here
/// and not a lock beside it: whoever takes over changes that row, so either he waits for this statement, or
/// this one sees what he has written.
///
/// `sql` is given the condition under which it may write.
async fn Desk::alone(
  self : Desk,
  given : Given,
  sql : (String) -> String,
) -> Array[@driver.SqlRow] raise @run.Stop {
  let sql = "\{self.while_ours(given)} \{sql("EXISTS (SELECT 1 FROM ours)")}"
  for left = Attempts - 1; ; left = left - 1 {
    let rows = self.driver.query(sql, given.values) catch {
      err =>
        match self.stop(err) {
          Again(_) if left > 0 && !@async.is_being_cancelled() => continue
          stop => raise stop
        }
    }
    if rows.is_empty() {
      self.still_ours()
    }
    return rows
  }
}

///|
/// The row of this version, held until the end, by the name `ours`: there is none where another has taken
/// over. It has the parameter after those that are given already.
fn Desk::while_ours(self : Desk, given : Given) -> String {
  let hold = if self.driver.dialect() is Postgres { " FOR SHARE" } else { "" }
  "WITH ours AS (SELECT 1 FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1 AND \"fingerprint\" = \{given.word(self.program.fingerprint)}\{hold})"
}

///|
async fn Desk::still_ours(self : Desk) -> Unit raise @run.Stop {
  let rows = self.glance(
    "SELECT \"fingerprint\" FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1",
    [],
  )
  self.ours(rows.get(0).bind(row => row.get_at(0)))
}

///|
/// The values that are sent with a statement. Each is named where it stands in it, one after the other.
priv struct Given {
  desk : Desk
  values : Array[@driver.SqlValue]
}

///|
fn Desk::given(self : Desk) -> Given {
  { desk: self, values: [], }
}

///|
fn Given::word(self : Given, value : String) -> String {
  self.values.push(Text(value))
  self.desk.parameter(self.values.length(), Text(0, 0))
}

///|
fn Given::whole(self : Given, value : Int64) -> String {
  self.values.push(Int(value))
  self.desk.parameter(self.values.length(), Int)
}

///|
/// The error of a driver may come out of a function that can raise anything, and there is no other
/// way to ask whether it is one.
fn driver_error(err : Error) -> @driver.DriverError? {
  match err {
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      Some(RetryableConflict(sqlstate~, message~))
    @driver.DriverError::ConnectionFailed(m) => Some(ConnectionFailed(m))
    @driver.DriverError::ConnectionBusy(m) => Some(ConnectionBusy(m))
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      Some(UniqueViolation(constraint~, message~))
    @driver.DriverError::ForeignKeyViolation(message~) =>
      Some(ForeignKeyViolation(message~))
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      Some(CheckViolation(constraint~, message~))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      Some(NotNullViolation(column~, message~))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      Some(QueryFailed(sqlstate~, message~))
    @driver.DriverError::TransactionCapability(m) =>
      Some(TransactionCapability(m))
    @driver.DriverError::Unsupported(m) => Some(Unsupported(m))
    @driver.DriverError::Closed => Some(Closed)
    _ => None
  }
}

///|
fn Desk::stop(self : Desk, err : Error) -> @run.Stop {
  match driver_error(err) {
    Some(e) => self.tables.stop_of(e)
    None => @run.Stop::from(err, at="what comes from outside")
  }
}

///|
/// How often something is tried before it is left to somebody, and how long lies between two times
/// that count.
fn Desk::patience(self : Desk) -> (Int32, Int64) {
  match self.program.unfinished {
    Some(u) => (u.tries, u.apart)
    None => (3, 60_000L)
  }
}

///|
fn Desk::parameter(self : Desk, number : Int32, ty : @plan.TypePlan) -> String {
  self.tables.parameter(ty, number)
}
