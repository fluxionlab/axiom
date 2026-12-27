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
  settings~ : Map[String, @plan.Value] = Map([]),
  digest_keys~ : Map[String, Bytes] = Map([]),
) -> Bench {
  let driver = @driver.SqliteDriver::open_memory()
  opened(driver, None, program, codes, new_id, settings, digest_keys)
}

///|
/// Opens it in the database of this address, in a schema of this name that is made for it: many
/// applications have room in one database. The address is one `on_postgres` has given and no other,
/// for only those are of a database that may be dropped.
pub async fn Bench::postgres(
  url~ : String,
  schema~ : String,
  max_connections~ : Int32 = 4,
  program : @plan.Program,
  codes : @code.Codes,
  new_id? : () -> String,
  settings~ : Map[String, @plan.Value] = Map([]),
  digest_keys~ : Map[String, Bytes] = Map([]),
) -> Bench {
  guard schema.has_prefix("axiom_test_") &&
    schema.length() <= 63 &&
    schema.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '_')) else {
    raise @run.Stop::Broken("not the name of a schema for a test: \{schema}")
  }
  {
    let first = @driver.PostgresDriver::open(url, max_connections=1)
    let making : &@driver.DatabaseDriver = first
    defer @async.protect_from_cancel(() => making.close())
    ignore(making.execute("CREATE SCHEMA \"\{schema}\"", []))
  }
  let mark = if url.contains("?") { "&" } else { "?" }
  let driver = @driver.PostgresDriver::open(
    "\{url}\{mark}options=-csearch_path%3D\{schema}",
    max_connections~,
  )
  opened(driver, Some(schema), program, codes, new_id, settings, digest_keys)
}

///|
async fn opened(
  driver : &@driver.DatabaseDriver,
  schema : String?,
  program : @plan.Program,
  codes : @code.Codes,
  new_id : (() -> String)?,
  settings : Map[String, @plan.Value],
  digest_keys : Map[String, Bytes],
) -> Bench {
  errdefer @async.protect_from_cancel(async fn() {
    driver.close() catch {
      _ => ()
    }
  })
  let clock = Dial::at(1_750_000_000_000L)
  let shelf : Shelf = { there: Map([]), }
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    program,
    clock=clock.clock(),
    blobs=Some(shelf),
    settings~,
    digest_keys~,
    in_test=true,
  )
  let env = match new_id {
    Some(f) => env.numbered(f)
    None => env
  }
  {
    engine: @engine.Engine::open(
      env,
      codes,
      post_commit=[],
      take_back=false,
      table=@meet.judged(program).table,
    ),
    clock,
    dialect: driver.dialect(),
    schema,
  }
}

///|
/// Takes all rows away, those of the kernel too, and leaves the tables. No dispatch may be under
/// way. Much quicker than another schema.
pub async fn Bench::clear(self : Bench) -> Unit {
  let env = self.engine.env
  let kernel : Array[@names.KernelTable] = [
    Event,
    Change,
    Request,
    Received,
    Personal,
    Erasing,
    Blob,
    Access,
    Trouble,
    Number,
  ]
  let all = [
    ..env.program.entities.map(e => @names.table(e.name)),
    ..kernel.map(t => @names.kernel_table(t)),
  ]
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    match self.dialect {
      Postgres => ignore(tx.execute("TRUNCATE \{all.join(", ")}", []))
      Sqlite =>
        // The references are looked at when it commits.
        for table in all {
          ignore(tx.execute("DELETE FROM \{table}", []))
        }
    }
  })
}

///|
/// Closes the connections and drops the schema.
pub async fn Bench::close(self : Bench) -> Unit {
  let driver = self.engine.env.driver
  defer @async.protect_from_cancel(() => driver.close())
  if self.schema is Some(schema) {
    ignore(driver.execute("DROP SCHEMA \"\{schema}\" CASCADE", []))
  }
}

///|
/// Which of the two databases it was that did not do.
#derive(Debug)
pub(all) suberror On {
  On(@driver.Dialect, Error)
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
  on_sqlite(program, codes, f) catch {
    error => raise On(Sqlite, error)
  }
  on_postgres(name, async fn(url) {
    let bench = Bench::postgres(url~, schema="axiom_test_bench", program, codes)
    closing(bench, f)
  }) catch {
    error => raise On(Postgres, error)
  }
}

///|
/// The first half of `on_both`: it needs no database but the one it makes in memory.
pub async fn on_sqlite(
  program : @plan.Program,
  codes : @code.Codes,
  f : async (Bench) -> Unit,
) -> Unit {
  closing(Bench::sqlite(program, codes), f)
}

///|
async fn closing(bench : Bench, f : async (Bench) -> Unit) -> Unit {
  errdefer @async.protect_from_cancel(async fn() {
    bench.close() catch {
      _ => ()
    }
  })
  // Whoever has caught it, or has let a worker do it, may not have seen this; and a test tells only of a failure what it says.
  let shows = () => {
    if bench.engine.broke().iter().find_first(w => w.has_prefix("ANEW-SHOWS: "))
      is Some(why) {
      fail(why)
    }
  }
  {
    errdefer shows()
    f(bench)
  }
  shows()
  bench.close()
}

///|
/// Makes a database `axiom_test_…` for the time `f` runs, and gives its address.
pub async fn on_postgres(name : String, f : async (String) -> Unit) -> Unit {
  @driver.with_isolated_pg_db(name, max_connections=1, async fn(pg) {
    f(pg.url())
  })
}

///|
/// Puts rows there, one after the other: `(entity, id, cells)`. Columns with a value of their own may
/// be left out, and computed ones have to be.
pub async fn Bench::seed(
  self : Bench,
  rows : Array[(String, String, @plan.Cells)],
) -> Unit {
  for row in rows {
    let (entity, id, cells) = row
    @engine.seed(self.engine, { entity, id, }, cells)
  }
}

///|
/// A whole table, by id, for comparing what is there with what should be.
pub async fn Bench::table(self : Bench, entity : String) -> Array[@plan.Stored] {
  let tables = self.engine.tables
  let rows = self.engine.env.driver
    .query(
      "SELECT \{tables.columns(entity, "t")} FROM \{@names.table(entity)} t",
      [],
    )
    .map(row => tables.read(entity, row))
  rows.sort_by((a, b) => if a.key.before(b.key) { -1 } else { 1 })
  rows
}

///|
/// Holds one dispatch at chosen points until it is let go, and writes down what it held. Each
/// dispatch has its own: `engine.probed(stops.probe())`.
pub struct Stops {
  priv hold : (@run.Point) -> Bool
  priv seen : Array[@run.Point]
  /// Where it stands now.
  priv mut at : @run.Point?
  /// It has stood there, and nobody has been told yet.
  priv mut news : Bool
  priv changed : @cond_var.Cond
}

///|
pub fn Stops::new(hold : (@run.Point) -> Bool) -> Stops {
  { hold, seen: [], at: None, news: false, changed: @cond_var.Cond(), }
}

///|
/// Returns when a dispatch stands at such a point: for each time it stands there once.
pub async fn Stops::reached(self : Stops) -> @run.Point {
  for ;; {
    if self.news && self.at is Some(point) {
      self.news = false
      return point
    }
    self.changed.wait()
  }
}

///|
/// It goes on, to the next such point or to its end.
pub fn Stops::let_go(self : Stops) -> Unit {
  self.at = None
  self.news = false
  self.changed.broadcast()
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
  {
    at: async fn(point) {
      self.seen.push(point)
      if (self.hold)(point) {
        self.at = Some(point)
        self.news = true
        self.changed.broadcast()
        while self.at is Some(_) {
          self.changed.wait()
        }
      }
    },
    leaves_out: spot => without.contains(spot),
    unchecked,
  }
}

///|
/// Large objects, kept as long as the bench is.
priv struct Shelf {
  there : Map[String, Bytes]
}

///|
impl @run.BlobStore for Shelf with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @run.BlobStore for Shelf with fn get(self, key) {
  self.there.get(key)
}

///|
impl @run.BlobStore for Shelf with fn delete(self, key) {
  self.there.remove(key)
}
