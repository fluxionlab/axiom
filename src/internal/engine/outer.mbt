// The transaction around a dispatch, and beginning again.

///|
/// One attempt at one transaction. Only `dispatch` and `together` make one.
pub struct Run {
  priv engine : Engine
  priv held : @hold.Held
  priv memory : Memory
  /// How many random codes this attempt has asked for, and how many ids.
  priv mut draws : Int32
  priv mut ids : Int32
  /// The ids of the rows the dispatch under way makes, by which birth each is.
  priv births : Map[String, String]
  /// The numbers of sequences this transaction was given, and how many of them the dispatches before the
  /// one under way have used.
  priv numbers : Array[Numbered]
  priv mut counted : Int32
  /// The transaction is there for one dispatch alone.
  priv alone : Bool
  priv after : Array[async () -> Unit]
  /// The entities it has changed.
  priv changed : Map[String, Unit]
  /// What queries in it have shown, written down in it.
  priv looks : Array[@read.Look]
  /// What was gone by and is not held, for that was not foreseen. The next attempt holds it.
  priv mut lacks : String?
  /// The first thing that went wrong in it: nothing more is done in it, and it does not commit,
  /// whether the application has caught the error or not.
  priv mut failed : @run.Stop?
  /// One dispatch or query after the other, however they are begun.
  priv turn : @async.Mutex
  /// So many have been begun and are not through.
  priv mut begun : Int32
  /// The transaction is over, one way or the other.
  priv mut over : Bool
}

///|
/// Whether anything more can be done in it.
fn Run::open(self : Run) -> Unit raise @run.Stop {
  if self.over {
    raise Broken(
      "the transaction of the application is over, and something still uses it",
    )
  }
  if self.failed is Some(_) {
    raise Broken(
      "a dispatch in this transaction was refused or broke, and nothing more is done in it",
    )
  }
}

///|
/// One dispatch or query of it, when those begun before are through. What goes wrong is kept: also
/// where somebody has given up waiting for it, which no `catch` sees.
async fn[T] Run::does(
  self : Run,
  what : String,
  f : async () -> T,
) -> T raise @run.Stop {
  self.begun += 1
  defer {
    self.begun -= 1
  }
  errdefer ignore(self.noted(Broken("\{what} in this transaction was cut off")))
  self.turn.acquire()
  defer self.turn.release()
  self.open() catch {
    stop => raise self.noted(stop)
  }
  f() catch {
    error => raise self.noted(@run.Stop::from(error, at=what))
  }
}

///|
/// The same stop; the first of them is what the transaction fails with.
fn Run::noted(self : Run, stop : @run.Stop) -> @run.Stop {
  if self.failed is None {
    self.failed = Some(stop)
  }
  stop
}

///|
/// What has to be told of a run in which something went wrong before, whatever has come after. To
/// begin again and an error are not for the application to pass over; a refusal it may answer with
/// one of its own.
fn Run::was(self : Run) -> @run.Stop? {
  match self.failed {
    Some(Refused(_, ..)) | None => None
    stop => stop
  }
}

///|
/// What one attempt leaves to the next.
priv struct Memory {
  /// What the attempts so far have found is needed. The next one takes all of it at the start.
  known : @hold.Wanted
  /// The random codes drawn, with what was asked for: the next attempt is given the same.
  codes : Array[(Int32, String, String)]
  /// The ids of new rows, likewise: a key can have one in it, and would have another name each time.
  ids : Array[String]
  /// The rows the decision of an interaction has handed over, by its name: what they will bring about is
  /// foreseen from the start then.
  decided : Map[String, Array[(String, @plan.Cells)]]
  /// It begins again only because more was found to be needed than was known.
  mut more : Bool
  /// The rule that has done something of which it was not foreseen that it may.
  mut unforeseen : String?
  /// What queries have shown the application in attempts that came to nothing: it has seen it all the
  /// same, so that is written down in a transaction of its own.
  looks : Array[@read.Look]
  /// When it was asked for, however often it is tried.
  since : Int64
}

///|
/// So many attempts, then it is left: nothing is done, and the database has had no time for it.
let most_attempts : Int32 = 15

///|
/// So many times it may begin again only because it has found out what else it needs, without that
/// being counted among the attempts.
let most_found : Int32 = 64

///|
/// Milliseconds a statement waits for a lock. SQLite waits as long for its one connection.
let lock_timeout : Int32 = 5000

///|
/// To be done once the transaction has committed, in this order, each by itself: one that raises
/// is put among the troubles, and neither the others nor the answer hang on it. Dropped when the
/// transaction begins again. Lost when the process ends in between: what must not be lost is a
/// process.
pub fn Run::after_commit(
  self : Run,
  f : async () -> Unit,
) -> Unit raise @run.Stop {
  if self.over {
    raise Broken(
      "the transaction of the application is over, and something still uses it",
    )
  }
  self.after.push(f)
}

///|
/// The outer layer: one dispatch in a transaction of its own. `Again` begins a new transaction with
/// all that is known to be needed, 15 times at most. `Again` is raised after that, and where no
/// connection came free: nothing was done, and nothing is wrong with it. Returns after the
/// commit and after what was hung on it.
pub async fn dispatch(
  engine : Engine,
  cause : @run.Cause,
) -> @run.Outcome raise @run.Stop {
  let cause = copied_cause(cause)
  attempts(engine, alone=true, run => step(run, cause), before=memory => {
    rehearse(engine, cause, memory)
  }) catch {
    error => {
      let stop = @run.Stop::from(error, at="a dispatch")
      if stop is Broken(why) && engine.env.in_test {
        engine.broke.push(why)
      }
      raise stop
    }
  }
}

///|
/// The outer layer for a transaction of the application: `f` may `step` several times. It is run
/// again from its start when anything in it has to begin again, so it does nothing outside the
/// database. It commits when `f` returns and the run is not spent, even where `f` has caught the
/// error. An attempt that takes longer than `within`, in milliseconds, is rolled back, and `Broken`:
/// what it holds nobody else can change.
pub async fn[T] together(
  engine : Engine,
  within~ : Int64,
  f : async (Run) -> T,
) -> T {
  attempts(engine, alone=false, run => {
    @async.with_timeout(
      if within > 2147483647L {
        2147483647
      } else {
        within.to_int()
      },
      () => f(run),
      error=TookLonger,
    )
  })
}

///|
/// The time `together` was given is over.
priv suberror TookLonger

///|
async fn[T] attempts(
  engine : Engine,
  alone~ : Bool,
  before~ : async (Memory) -> Unit = async fn(_) {  },
  f : async (Run) -> T,
) -> T {
  let memory : Memory = {
    known: @hold.Wanted::new(),
    codes: [],
    ids: [],
    decided: Map([]),
    more: false,
    unforeseen: None,
    looks: [],
    since: (engine.env.clock)(),
  }
  // Also where it raises in the end.
  let mut had : Array[@read.Look] = []
  defer @async.protect_from_cancel(() => keep_lost(engine, memory, had))
  let mut tried = 0
  let mut found = 0
  for ;; {
    before(memory)
    let known = memory.known.weight()
    memory.more = false
    let (run, done) = attempt(engine, memory, alone, f) catch {
      @run.Stop::Again(why) => {
        tell(engine.env, Again(why))
        if memory.more {
          // Each time more is known than before, so that this comes to an end.
          guard memory.known.weight() > known else {
            raise @run.Stop::Broken(
              "it began again to hold more, and knew of nothing more: \{why}",
            )
          }
          found += 1
        }
        if !memory.more || found > most_found {
          tried += 1
        }
        guard tried < most_attempts else {
          raise @run.Stop::Again(
            "it had to begin again \{tried} times, the last time because \{why}",
          )
        }
        continue
      }
      // Whoever has waited that long does not wait as long once more.
      NoConnection(why) => raise @run.Stop::Again(why)
      error => {
        // Nothing of it has been done. Nobody but the kernel can put that right, and whoever has asked may
        // not be there any more: so it stands among the troubles.
        if memory.unforeseen is Some(rule) {
          trouble(engine, "not_foreseen", rule)
        }
        raise error
      }
    }
    had = run.looks
    // It has committed. Whoever gives up waiting now is told all the same what came of it.
    @async.protect_from_cancel(() => after(run))
    return done
  }
}

///|
priv suberror NoConnection {
  NoConnection(String)
}

///|
/// A connection, and a transaction on it. Whoever asks for one in the middle of another transaction
/// of the application may wait for himself, so that this has an end.
async fn begin(engine : Engine) -> &@driver.TransactionConn {
  let driver = engine.env.driver
  @async.with_timeout(
    engine.connection_within,
    () => {
      driver.begin_transaction(ReadCommitted) catch {
        error => raise @run.stop_of(error)
      }
    },
    error=NoConnection(
      "no connection has come free in \{engine.connection_within} ms: most likely the application itself is asked for something within one of its transactions, where only the transaction may be asked",
    ),
  )
}

///|
/// One transaction. Either all of it is committed, or this raises and nothing is; but for a
/// connection lost while it commits, when nobody can tell: that is `Broken` and never `Again`, or it
/// might be done twice.
async fn[T] attempt(
  engine : Engine,
  memory : Memory,
  alone : Bool,
  f : async (Run) -> T,
) -> (Run, T) {
  let driver = engine.env.driver
  let begun = begin(engine)
  let line = Line::over(begun)
  let tx : &@driver.TransactionConn = line
  // However it ends, be it that somebody has given up waiting: nothing stays open.
  errdefer @async.protect_from_cancel(async fn() {
    line.end()
    driver.rollback(begun) catch {
      _ => ()
    }
  })
  let mut run : Run = {
    engine,
    held: @hold.Held::none(tx),
    memory,
    draws: 0,
    ids: 0,
    births: Map([]),
    numbers: [],
    counted: 0,
    alone,
    after: [],
    changed: Map([]),
    looks: [],
    lacks: None,
    failed: None,
    turn: @async.Mutex(),
    begun: 0,
    over: false,
  }
  defer {
    run.over = true
  }
  let done = try {
    if tx.dialect() is Postgres {
      let found = tx.query(
        "SELECT set_config('jit', 'off', true), set_config('lock_timeout', $1, true), current_schema(), \{@land.current_lock}",
        [Text("\{lock_timeout}ms")],
      ) catch {
        error => raise @run.stop_of(error)
      }
      if found is [row] && row.get_at(2) is Some(Text(schema)) {
        run = { ..run, held: @hold.Held::none(tx, schema~), }
      }
    }
    // A dispatch by somebody with a row asks it together with whether he may: see `asked`.
    if !alone {
      engine.tables.still_current(
        engine.env,
        tx,
        locked=tx.dialect() is Postgres,
      )
    }
    let done = f(run)
    if run.failed is Some(_) {
      raise @run.Stop::Broken(
        "a dispatch in this transaction was refused or broke, so none of it can stay",
      )
    }
    guard run.begun == 0 else {
      raise @run.Stop::Broken(
        "the transaction of the application ends while something in it is still under way: wait for all it has begun",
      )
    }
    tell(engine.env, BeforeCommit)
    done
  } catch {
    error => {
      memory.known.also(run.held.known())
      memory.looks.append(run.looks)
      // The dispatch that was under way then was cut off by this, and is not what went wrong.
      if error is TookLonger {
        raise @run.Stop::Broken(
          "a transaction of the application took longer than it said it would",
        )
      }
      match run.was() {
        Some(stop) => raise stop
        None => ()
      }
      match error {
        @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
          raise @run.stop_of(RetryableConflict(sqlstate~, message~))
        @driver.DriverError::ConnectionFailed(why) =>
          raise @run.stop_of(ConnectionFailed(why))
        @driver.DriverError::ConnectionBusy(why) =>
          raise @run.stop_of(ConnectionBusy(why))
        error => raise error
      }
    }
  }
  @async.protect_from_cancel(async fn() {
    line.end()
    driver.commit(begun) catch {
      error => {
        memory.looks.append(run.looks)
        raise at_commit(error)
      }
    }
  })
  (run, done)
}

///|
/// What an error means that comes when a transaction is to commit.
fn at_commit(error : @driver.DriverError) -> @run.Stop {
  match error {
    // The database says that it has rolled back.
    RetryableConflict(..) => @run.stop_of(error)
    UniqueViolation(..)
    | ForeignKeyViolation(..)
    | CheckViolation(..)
    | NotNullViolation(..)
    | TransactionCapability(_) => @run.stop_of(error)
    _ =>
      Broken(
        "the connection was lost while the transaction was to commit, and whether it did is not known",
      )
  }
}

///|
async fn after(run : Run) -> Unit noraise {
  let engine = run.engine
  if !run.changed.is_empty() {
    engine.bells.ring(run.changed.keys().collect())
  }
  // It has committed: from here on nothing may make it look as if it had not.
  tell(engine.env, AfterCommit) catch {
    _ => ()
  }
  for i, f in run.after {
    f() catch {
      _ => trouble(engine, "after_commit", "\{i}")
    }
  }
}

///|
/// Writes down what was shown in attempts that were rolled back, but for what the one that has
/// committed has shown again and written down itself. Where it cannot be written, that is something
/// for somebody to look at.
async fn keep_lost(
  engine : Engine,
  memory : Memory,
  had : Array[@read.Look],
) -> Unit {
  let lost = []
  for look in memory.looks {
    let same = (other : @read.Look) => { ..other, at: look.at, } == look
    if !had.iter().any(same) && !lost.iter().any(same) {
      lost.push(look)
    }
  }
  guard lost is [_, ..] else { return }
  let env = engine.env
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    @read.keep_looks(tx, engine.tables, lost)
  }) catch {
    _ => trouble(engine, "looks", lost[0].act)
  }
}

///|
/// Puts something among the troubles, in a transaction of its own. Nothing hangs on it.
async fn trouble(engine : Engine, kind : String, at : String) -> Unit noraise {
  let env = engine.env
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    @land.note(
      tx,
      engine.tables,
      { kind, at, row: None, due: None, },
      at=(env.clock)(),
    )
  }) catch {
    _ => engine.unheard.val += 1
  }
}

///|
/// Tells the test beside it, if there is one, where the dispatch stands.
async fn tell(env : @run.Env, point : @run.Point) -> Unit raise @run.Stop {
  guard env.probe is Some(probe) else { return }
  (probe.at)(point) catch {
    error => raise @run.Stop::from(error, at="the test beside the dispatch")
  }
}

///|
/// A code nobody can foretell. An attempt after another is given the codes that one was given, in
/// the order they were asked for, as long as the same is asked for.
fn Run::random_code(
  self : Run,
  length : Int32,
  among : String,
) -> String raise @run.Stop {
  let codes = self.memory.codes
  let at = self.draws
  self.draws += 1
  if codes.get(at) is Some((l, a, code)) {
    if l == length && a == among {
      return code
    }
    codes.truncate(at)
  }
  guard @random.code(length, among) is Some(code) else {
    raise Broken(
      "a random code needs a length and at least two different characters",
    )
  }
  codes.push((length, among, code))
  code
}
