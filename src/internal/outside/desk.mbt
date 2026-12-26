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
/// What to do when the connection is lost while a transaction is to commit: nobody knows then whether
/// what it wrote is there.
priv enum Unsure {
  /// It ends here. The next round reads anew what there is, and goes by that. `Again` is raised, which
  /// is no trouble and which nobody in this package begins anew for.
  NextRound
  /// It is done anew, as if it had not committed. Only where it writes nothing, where doing it twice
  /// writes the same and answers the same, or where it finds what it has written and goes by that; and
  /// where something would be lost if it ended here.
  Anew
  /// Somebody has asked for it and waits for the answer: he is told to look before he asks again.
  LookFirst
}

///|
/// A transaction of this package's own, never one in which something is dispatched. A process whose
/// version has been replaced writes nothing any more, so that it neither counts nor concludes what
/// the new one is to do.
async fn[T] Desk::within(
  self : Desk,
  unsure~ : Unsure = NextRound,
  f : async (&@driver.TransactionConn) -> T,
) -> T raise @run.Stop {
  self.of_any_version(unsure~, async fn(tx) {
    (self.current)(tx)
    f(tx)
  })
}

///|
/// The same for what is only written down: that is right whoever does it.
async fn[T] Desk::of_any_version(
  self : Desk,
  unsure~ : Unsure = NextRound,
  f : async (&@driver.TransactionConn) -> T,
) -> T raise @run.Stop {
  for left = Attempts - 1; ; left = left - 1 {
    let to_commit = Ref(false)
    return @driver.with_transaction(self.cap, self.driver, async fn(tx) {
      let done = f(tx)
      to_commit.val = true
      done
    }) catch {
      err => {
        let stop = self.stop(err)
        guard stop is Again(_) else { raise stop }
        if to_commit.val &&
          driver_error(err) is Some(error) &&
          @run.may_have_committed(error) {
          match unsure {
            NextRound => raise Again(@run.not_known_whether_committed)
            LookFirst =>
              raise Broken(
                "the connection was lost while this was to commit, and it may have been done: look at what is left over before you ask for it again",
              )
            Anew => ()
          }
        }
        if left == 0 || @async.is_being_cancelled() {
          raise stop
        }
        continue
      }
    }
  }
}

///|
/// Reads with one statement by itself. Where the connection is lost it reads once more: that writes nothing,
/// and nobody may come back to what was to be done with it.
async fn Desk::glance(
  self : Desk,
  sql : String,
  sent : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise @run.Stop {
  for left = Attempts - 1; ; left = left - 1 {
    return self.driver.query(sql, sent) catch {
      err =>
        match self.stop(err) {
          Again(_) if left > 0 && !@async.is_being_cancelled() => continue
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
