///|
/// A clock that stands still until it is told to go on.
pub struct Dial {
  priv mut ms : Int64
}

///|
pub fn Dial::at(ms : Int64) -> Dial {
  { ms, }
}

///|
/// Goes on by so many milliseconds; whoever sleeps until then wakes.
pub fn Dial::pass(self : Dial, ms : Int64) -> Unit {
  self.ms = self.ms + ms
}

///|
pub impl @run.Clock for Dial with fn now(self) {
  self.ms
}

///|
pub impl @run.Clock for Dial with fn sleep(self, ms) {
  raise @run.Broken("not written yet")
}

///|
/// One application, open on a database of its own.
pub struct Bench {
  engine : @engine.Engine
  clock : Dial
  dialect : @driver.Dialect
}

///|
/// Runs it on SQLite and on PostgreSQL, each time on an empty database that is dropped afterwards.
/// An error says which of the two it was.
pub async fn on_both(
  name : String,
  program : @plan.Program,
  codes : @code.Codes,
  probe? : @run.Probe,
  f : async (Bench) -> Unit,
) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Several connections at once make sense on PostgreSQL only.
pub async fn on_postgres(
  name : String,
  program : @plan.Program,
  codes : @code.Codes,
  probe? : @run.Probe,
  f : async (Bench) -> Unit,
) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Puts rows there: `(entity, id, cells)`. Columns with a value of their own may be left out, and
/// computed ones have to be: they are worked out here, by the same function as in a dispatch.
pub async fn Bench::seed(
  self : Bench,
  rows : Array[(String, String, @plan.Cells)],
) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// A whole table, by id, for comparing what is there with what should be.
pub async fn Bench::table(self : Bench, entity : String) -> Array[@plan.Stored] {
  raise @run.Broken("not written yet")
}

///|
/// Holds dispatches at chosen points until they are let go, and writes down what they held.
pub struct Stops {
  priv hold : (@run.Point) -> Bool
  priv seen : Array[@run.Point]
}

///|
pub fn Stops::new(hold : (@run.Point) -> Bool) -> Stops {
  { hold, seen: [], }
}

///|
/// Returns when a dispatch stands at such a point.
pub async fn Stops::reached(self : Stops) -> @run.Point {
  raise @run.Broken("not written yet")
}

///|
pub fn Stops::let_go(self : Stops) -> Unit {
  abort("not written yet")
}

///|
/// All the points passed so far, the locks among them with their reasons.
pub fn Stops::seen(self : Stops) -> Array[@run.Point] {
  self.seen.copy()
}

///|
/// `without`: the locks left out; `unchecked`: the check of what is written is left out too.
pub fn Stops::probe(
  self : Stops,
  without~ : Array[@plan.Why] = [],
  unchecked~ : Bool = false,
) -> @run.Probe {
  abort("not written yet")
}
