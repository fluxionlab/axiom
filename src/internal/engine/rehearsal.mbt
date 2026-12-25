///|
/// Tries the decision to learn what it will ask for, and gives that together with `known`. Called by
/// `dispatch` before each of its attempts, where the interaction has guarded reads and the database
/// is PostgreSQL. SQLite has nothing to gain by it, and in a transaction of the application the
/// snapshot would not see what the dispatches before this one have written.
///
/// It opens a transaction of its own, `REPEATABLE READ, READ ONLY`, and closes it before the one that
/// writes begins: two statements of a decision then see rows that were there at one time, and an
/// index into them does not go too far. That the database lets nothing be written in it is what
/// keeps it from leaving a trace; besides, it is given neither a `Run` nor what is held.
///
/// In it who is admitted, the payload, the same key, `whose` and `needs` are asked first. If one of
/// them is not as it should be, or it was done before, the decision is not tried. Whatever the
/// decision raises counts for nothing, and what it had asked for until then counts all the same: the
/// rows, the sets with their anchors, the keys. For the rows it hands over the cascade is gone
/// through as well, for the locks that will take.
///
/// All of this is a hint and never an answer. An error of the snapshot is as if it had not been
/// tried. What is missing is found under the locks, and what is too much is only waited for.
pub async fn rehearse(
  engine : Engine,
  cause : @run.Cause,
  known : @hold.Wanted,
) -> @hold.Wanted {
  raise @run.Broken("not written yet")
}
