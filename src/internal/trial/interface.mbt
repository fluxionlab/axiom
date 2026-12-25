///|
/// A clock that stands still until it is told to go on. Nothing sleeps by it: a test does the rounds
/// itself.
pub struct Dial {
  priv mut ms : Int64
}

///|
pub fn Dial::at(ms : Int64) -> Dial {
  { ms, }
}

///|
pub fn Dial::pass(self : Dial, ms : Int64) -> Unit {
  self.ms = self.ms + ms
}

///|
/// What `Env::new` takes.
pub fn Dial::clock(self : Dial) -> () -> Int64 {
  () => self.ms
}

///|
/// One application, open on tables of its own.
pub struct Bench {
  engine : @engine.Engine
  clock : Dial
  dialect : @driver.Dialect
  /// The schema it has on PostgreSQL.
  priv schema : String?
}

///|
/// Opens it in memory on SQLite.
pub async fn Bench::sqlite(
  program : @plan.Program,
  codes : @code.Codes,
  new_id? : () -> String,
) -> Bench {
  raise @run.Broken("not written yet")
}

///|
/// Opens it in the database of this address, in a schema of this name that is made for it: many
/// applications have room in one database. The address is one `on_postgres` has given, or that of
/// the database for tests; the name begins with `axiom_test_`.
pub async fn Bench::postgres(
  url~ : String,
  schema~ : String,
  max_connections~ : Int32 = 4,
  program : @plan.Program,
  codes : @code.Codes,
  new_id? : () -> String,
) -> Bench {
  raise @run.Broken("not written yet")
}

///|
/// Takes all rows away, those of the kernel too, and leaves the tables. No dispatch may be under
/// way. Much quicker than another schema.
pub async fn Bench::clear(self : Bench) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Closes the connections and drops the schema.
pub async fn Bench::close(self : Bench) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Runs it on SQLite and on PostgreSQL, each time on empty tables that are dropped afterwards. An
/// error says which of the two it was.
pub async fn on_both(
  name : String,
  program : @plan.Program,
  codes : @code.Codes,
  f : async (Bench) -> Unit,
) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Makes a database `axiom_test_…` for the time `f` runs, and gives its address.
pub async fn on_postgres(name : String, f : async (String) -> Unit) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// Puts rows there, one after the other: `(entity, id, cells)`. Columns with a value of their own may
/// be left out, and computed ones have to be.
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
/// Holds one dispatch at chosen points until it is let go, and writes down what it held. Each
/// dispatch has its own: `engine.probed(stops.probe())`.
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
/// `without`: the places left out, as `Program::rows_for` and `keys_for` give them; `unchecked`: both
/// checks are left out.
pub fn Stops::probe(
  self : Stops,
  without~ : Array[@plan.Spot] = [],
  unchecked~ : Bool = false,
) -> @run.Probe {
  abort("not written yet")
}
