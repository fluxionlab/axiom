///|
/// Tries the decision to learn what it will ask for, and adds that to what is known. Called by
/// `dispatch` before each of its attempts, where the interaction has guarded reads and the database
/// is PostgreSQL. SQLite has nothing to gain by it, and in a transaction of the application the
/// snapshot would not see what the dispatches before this one have written.
///
/// It opens a transaction of its own, `REPEATABLE READ, READ ONLY`, and closes it before the one that
/// writes begins: two statements of a decision then see rows that were there at one time, and an
/// index into them does not go too far. That the database lets nothing be written in it is what
/// keeps it from leaving a trace.
///
/// In it who is admitted, the payload, the same key, `whose` and `needs` are asked first. If one of
/// them is not as it should be, or it was done before, the decision is not tried. Whatever the
/// decision raises counts for nothing, and what it had asked for until then counts all the same: the
/// rows, the sets with their anchors, the keys. For the rows it hands over the cascade is gone
/// through as well, for the locks that will take.
///
/// All of this is a hint and never an answer. An error of the snapshot is as if it had not been
/// tried. What is missing is found under the locks, and what is too much is only waited for.
async fn rehearse(engine : Engine, cause : @run.Cause, memory : Memory) -> Unit {
  let driver = engine.env.driver
  guard driver.dialect() is Postgres && reads_of(engine, cause) else { return }
  let begun = begin(engine) catch {
    @run.Stop::Broken(_) as stop => raise stop
    NoConnection(why) => raise @run.Stop::Again(why)
    _ => return
  }
  let whose = engine.whose_turn()
  let line = Line::over(begun, whose)
  let tx : &@driver.TransactionConn = line
  let dry = @hold.Wanted::new()
  let run : Run = {
    engine,
    held: @hold.Held::none(tx),
    memory,
    draws: 0,
    ids: 0,
    births: Map([]),
    numbers: Map([]),
    alone: true,
    after: [],
    changed: Map([]),
    looks: [],
    lacks: None,
    failed: None,
    turn: @async.Mutex(),
    begun: 0,
    over: false,
    whose,
  }
  // However it ends, be it that somebody has given up waiting, which no `catch` sees.
  errdefer @async.protect_from_cancel(async fn() {
    line.end()
    driver.rollback(begun) catch {
      _ => ()
    }
  })
  let mut lost = false
  try {
    // Before any other statement, or the database does not take it.
    ignore(
      tx.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY", []),
    )
    ignore(try_out(run, cause, dry))
  } catch {
    error => lost = error is @run.Stop::Outdated
  }
  @async.protect_from_cancel(async fn() {
    line.end()
    driver.rollback(begun) catch {
      _ => ()
    }
  })
  guard !lost else { return }
  memory.known.also(dry)
  tell(engine.env, Rehearsed)
}

///|
async fn try_out(
  run : Run,
  cause : @run.Cause,
  dry : @hold.Wanted,
) -> @run.Outcome {
  match cause {
    Asked(interaction~, by~, cells~, seen~) =>
      asked(run, interaction, by, cells, seen, None, Some(dry))
    Reported(received~, interaction~, by~, cells~) =>
      asked(run, interaction, by, cells, Map([]), Some(received), Some(dry))
    _ => raise @run.Stop::Broken("only what has a decision is tried")
  }
}

///|
/// Whether the interaction has a decision that asks for rows only it can name.
fn reads_of(engine : Engine, cause : @run.Cause) -> Bool {
  match cause {
    Asked(interaction~, ..) | Reported(interaction~, ..) =>
      engine.env.program.ask(interaction) is Some(ask) &&
      ask.decides &&
      ask.reads.iter().any(r => !(r is Peek(..)))
    _ => false
  }
}
