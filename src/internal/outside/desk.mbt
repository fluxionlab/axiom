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
  }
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
