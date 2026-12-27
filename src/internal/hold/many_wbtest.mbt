// Many rows at once, each as strongly as it is wanted: with as few statements as if all were wanted
// alike, in the one order, and with the same end as one by one.

///|
/// A transaction that puts down what is asked of it.
priv struct Watched {
  tx : &@driver.TransactionConn
  asked : Array[String]
}

///|
impl @driver.TransactionConn for Watched with fn tx_id(self) {
  self.tx.tx_id()
}

///|
impl @driver.TransactionConn for Watched with fn isolation(self) {
  self.tx.isolation()
}

///|
impl @driver.TransactionConn for Watched with fn dialect(self) {
  self.tx.dialect()
}

///|
impl @driver.TransactionConn for Watched with fn query(self, sql, sent) {
  self.asked.push(sql)
  self.tx.query(sql, sent)
}

///|
impl @driver.TransactionConn for Watched with fn execute(self, sql, sent) {
  self.asked.push(sql)
  self.tx.execute(sql, sent)
}

///|
impl @driver.TransactionConn for Watched with fn savepoint(self, name) {
  self.tx.savepoint(name)
}

///|
impl @driver.TransactionConn for Watched with fn release_savepoint(self, name) {
  self.tx.release_savepoint(name)
}

///|
impl @driver.TransactionConn for Watched with fn rollback_to_savepoint(
  self,
  name,
) {
  self.tx.rollback_to_savepoint(name)
}

///|
/// Of both entities, rows with something in them.
async fn with_values(driver : &@driver.DatabaseDriver) -> Unit {
  for entity in ["A", "B", "C"] {
    ignore(
      driver.execute(
        "CREATE TABLE \"\{entity}\" (\"id\" TEXT PRIMARY KEY, \"v\" BIGINT NOT NULL)",
        [],
      ),
    )
  }
}

///|
async fn puts(
  driver : &@driver.DatabaseDriver,
  entity : String,
  ids : Array[String],
) -> Unit {
  for some in ids.chunks(500) {
    ignore(
      driver.execute(
        "INSERT INTO \"\{entity}\" VALUES \{some.iter().map(id => "('\{id}', 0)").join(", ")}",
        [],
      ),
    )
  }
}

///|
fn number(i : Int32) -> String {
  "r\{100000 + i}"
}

///|
/// How many statements it takes to hold so many rows of each entity, the strengths taking turns; `later`:
/// some in the middle are held already, so that what comes before them is only tried.
async fn takes(
  driver : &@driver.DatabaseDriver,
  n : Int32,
  later : Bool,
) -> Int32 {
  let env = env_of(driver)
  let asked = []
  @driver.with_transaction(env.cap, driver, async fn(tx) {
    let held = Held::none(Watched::{ tx, asked, }, schema="public")
    if later {
      take(env, held, wants([(row("B", number(n / 2)), KeyShare)]))
    }
    asked.clear()
    let rows = []
    for entity in ["A", "B"] {
      for i in 0..<n {
        rows.push((row(entity, number(i)), all[(i * 3 + i / 7) % 4]))
      }
    }
    take(env, held, wants(rows))
    for one in rows {
      assert_true(held.row(one.0) is Some(has) && has.at_least(one.1))
    }
  })
  asked.length()
}

///|
/// Rows of two entities, and the doors of one of them. More than a thousand go in several statements.
async fn as_few(driver : &@driver.DatabaseDriver) -> Unit {
  with_values(driver)
  let ids = Array::makei(2500, number)
  puts(driver, "A", ids)
  puts(driver, "B", ids)
  let few = if driver.dialect() is Postgres { 3 } else { 2 }
  for later in [false, true] {
    for n in [4, 20, 150] {
      assert_eq((n, takes(driver, n, later)), (n, few))
    }
  }
  assert_eq(takes(driver, 1, false), few)
  // On PostgreSQL 1000 rows of the four strengths pass 1250 doors, and 2500 of them 3125.
  let more = if driver.dialect() is Postgres { (4, 10) } else { (2, 6) }
  assert_eq((takes(driver, 1000, false), takes(driver, 2500, false)), more)
}

///|
async test "sqlite: as many statements for one row as for a hundred and fifty, however strongly each is wanted" {
  as_few(@driver.SqliteDriver::open_memory())
}

///|
async test "postgres: as many statements for one row as for a hundred and fifty, however strongly each is wanted" {
  @driver.with_isolated_pg_db("hold_few", async fn(pg) { as_few(pg) })
}

///|
/// Numbers that look as if they were drawn.
priv struct Drawn {
  mut last : UInt32
}

///|
fn Drawn::below(self : Drawn, n : Int32) -> Int32 {
  self.last = self.last * 1103515245U + 12345U
  ((self.last >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// A way to take what is wanted, and what it gives of a row that it reads.
type Way = async (
  Held,
  Wanted,
  (String, @driver.SqlRow) -> Unit raise @run.Stop,
) -> Unit

///|
fn way_of(env : @run.Env) -> Way {
  async fn(held, wanted, got) {
    take(env, held, wanted, columns=_ => "t.\"id\", t.\"v\"", got~)
  }
}

///|
/// What comes of one try, told without the names of its rows. Another transaction holds some rows, has
/// changed some and removed others, and is done as soon as somebody waits for it. This one holds some
/// already, and wants more, of which some were never there.
priv struct End {
  how : String
  read : Array[String]
  waited : Bool
}

///|
async fn tried(
  driver : &@driver.DatabaseDriver,
  seed : Int32,
  name : String,
  way : Way,
) -> End {
  let drawn : Drawn = { last: seed.reinterpret_as_uint() * 7919U + 17U, }
  let key = (entity : String, i : Int32) => {
    row(entity, "\{name}\{seed}_\{10 + i}")
  }
  let short = (r : @plan.RowKey) => {
    "\{r.entity}\{r.id[r.id.length() - 2:].to_owned()}"
  }
  for entity in ["A", "B"] {
    puts(driver, entity, Array::makei(10, i => key(entity, i).id))
  }
  let other = driver.begin_transaction(ReadCommitted)
  let mine = driver.begin_transaction(ReadCommitted)
  let theirs : Map[@plan.RowKey, Unit] = Map([])
  for _ in 0..<drawn.below(4) {
    let r = key(["A", "B"][drawn.below(2)], drawn.below(10))
    theirs[r] = ()
    let sql = match drawn.below(3) {
      0 => "DELETE FROM \"\{r.entity}\" WHERE \"id\" = $1"
      1 => "UPDATE \"\{r.entity}\" SET \"v\" = \"v\" + 5 WHERE \"id\" = $1"
      _ =>
        "SELECT 1 FROM \"\{r.entity}\" WHERE \"id\" = $1\{lock_of(all[drawn.below(4)])}"
    }
    ignore(other.query(sql, [Text(r.id)]))
  }
  let held = Held::none(mine)
  let before = []
  for _ in 0..<(drawn.below(2) * drawn.below(4)) {
    let r = key(["A", "B"][drawn.below(2)], drawn.below(10))
    if !theirs.contains(r) {
      before.push((r, all[drawn.below(4)]))
    }
  }
  way(held, wants(before), (_, _) => ())
  let more = []
  for _ in 0..<(1 + drawn.below(14)) {
    // The last two are not there.
    more.push(
      (key(["A", "B"][drawn.below(2)], drawn.below(12)), all[drawn.below(4)]),
    )
  }
  let read = []
  let rows_read = []
  let ended : Ref[String?] = Ref(None)
  let waited = Ref(false)
  @async.with_task_group(async fn(group) {
    group.spawn_bg(async fn() {
      let how = try {
        way(held, wants(more), (entity, line) => {
          guard line.values is [Text(id), Int(v)] else {
            raise Broken("not what was asked for")
          }
          rows_read.push(row(entity, id))
          read.push("\{short(row(entity, id))}=\{v}")
        })
        "held"
      } catch {
        @run.Stop::Again(_) => "again"
        @run.Stop::Broken(why) => "broken: \{why}"
        e => raise e
      }
      ended.val = Some(how)
    })
    while ended.val is None {
      let waits = driver.query(
        "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
        [],
      )
      if !waits.is_empty() {
        waited.val = true
        break
      }
      @async.sleep(2)
    }
    driver.commit(other)
  })
  let how = ended.val.unwrap()
  let out = [how]
  if how == "held" {
    for taken in held.taken() {
      if taken is Row(r, strength, _) {
        out.push("\{short(r)} \{lock_of(strength)}")
      }
    }
    for r, _ in held.missed {
      out.push("\{short(r)} missed")
    }
    // What was read stands there still.
    let now = []
    for r in rows_read {
      let there = mine.query(
        "SELECT \"v\" FROM \"\{r.entity}\" WHERE \"id\" = $1",
        [Text(r.id)],
      )
      guard there is [one] && one.get_at(0) is Some(Int(v)) else {
        fail("\{short(r)} is not there")
      }
      now.push("\{short(r)}=\{v}")
    }
    assert_eq(read, now)
  }
  driver.rollback(mine)
  { how: out.join(", "), read, waited: waited.val, }
}

///|
/// All of these ways come to the same end, and those that read read the same.
async fn agree(
  driver : &@driver.DatabaseDriver,
  rounds : Int32,
  ways : Array[(String, Way)],
  reads~ : Array[String],
) -> Unit {
  with_values(driver)
  let (again, waited, missed) = (Ref(0), Ref(0), Ref(0))
  for seed in 0..<rounds {
    let first = tried(driver, seed, "first", ways[0].1)
    let mut one_read : Array[String]? = None
    for way in ways {
      let end = tried(driver, seed, way.0, way.1)
      assert_eq((seed, way.0, end.how), (seed, way.0, first.how))
      // What was read before it came to nothing is of no use to anybody.
      if end.how != "again" && reads.contains(way.0) {
        if one_read is Some(before) {
          assert_eq((seed, way.0, end.read), (seed, way.0, before))
        }
        one_read = Some(end.read)
      }
    }
    if first.how == "again" {
      again.val += 1
    }
    if first.waited {
      waited.val += 1
    }
    if first.how.contains("missed") {
      missed.val += 1
    }
  }
  // Each of them has happened, or nothing is shown.
  let least = rounds / 20
  assert_true(
    again.val >= least && waited.val >= least && missed.val >= least,
    msg="\{again.val} again, \{waited.val} waited, \{missed.val} missed",
  )
}

///|
async test "postgres: many at once come to the same end as one by one" {
  @driver.with_isolated_pg_db("hold_agree", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    agree(
      driver,
      120,
      [
        ("one", way_of(env_of(driver, probe=free))),
        ("many", way_of(env_of(driver))),
      ],
      reads=["many"],
    )
  })
}

///|
/// Two transactions at a time want the same rows of these entities, each as strongly as is drawn, and
/// name them in opposite orders. Gives how many had to wait.
async fn against(
  driver : &@driver.DatabaseDriver,
  rounds : Int32,
  entities : Array[String],
) -> Int32 {
  let ids = Array::makei(60, number)
  for entity in entities {
    puts(driver, entity, ids)
  }
  let env = env_of(driver)
  let drawn : Drawn = { last: 4711U, }
  let waited = Ref(0)
  for _ in 0..<rounds {
    @async.with_task_group(fn(group) {
      for who in 0..<2 {
        let rows = []
        for entity in entities {
          for id in ids {
            rows.push((row(entity, id), all[drawn.below(4)]))
          }
        }
        if who == 1 {
          rows.rev_in_place()
        }
        group.spawn_bg(async fn() {
          let tx = driver.begin_transaction(ReadCommitted)
          errdefer @async.protect_from_cancel(() => driver.rollback(tx))
          let since = @driver.current_time_ms()
          // A deadlock would raise.
          take(env, Held::none(tx, schema="public"), wants(rows))
          if @driver.current_time_ms() - since >= 5L {
            waited.val += 1
          }
          @async.sleep(5)
          driver.commit(tx)
        })
      }
    })
  }
  waited.val
}

///|
async test "postgres: two who want the same rows, named the other way round, never wait for each other in a circle" {
  @driver.with_isolated_pg_db("hold_against", async fn(pg) {
    with_values(pg)
    // Without doors, which would let one of them through before the other has come to the rows; and with.
    for entities in [["B"], ["C", "A"]] {
      let waited = against(pg, 60, entities)
      assert_true(waited >= 20, msg="\{entities[0]}: \{waited} waited")
    }
  })
}

///|
/// Some of these keys come before one that is held, and some after it. They go together, and still each before it is
/// tried once and each after it is waited for.
async test "postgres: of several keys those before one that is held are tried, and those after it waited for" {
  beside("keys_around", async fn(env, begin) {
    let names = ["a", "b", "c", "d", "e"]
    names.sort_by((a, b) => {
      number_of("public", a).compare(number_of("public", b))
    })
    let around = wants([], keys=[names[4], names[1], names[3], names[0]])
    for case in [(0, false), (1, false), (3, true), (4, true)] {
      let (theirs, waits) = case
      let one = begin()
      let two = begin()
      take(env, one, wants([], keys=[names[theirs]]))
      take(env, two, wants([], keys=[names[2]]))
      let started = @driver.current_time_ms()
      assert_true(got(env, two, around) is Err(_))
      assert_eq(
        (theirs, @driver.current_time_ms() - started >= 250L),
        (theirs, waits),
      )
      env.driver.rollback(two.tx())
      env.driver.rollback(one.tx())
    }
    // Where one before it is not to be had, those after it are not waited for first.
    let one = begin()
    let two = begin()
    take(env, one, wants([], keys=[names[0], names[3]]))
    take(env, two, wants([], keys=[names[2]]))
    let started = @driver.current_time_ms()
    assert_true(got(env, two, around) is Err(_))
    assert_true(@driver.current_time_ms() - started < 250L)
    env.driver.rollback(two.tx())
    env.driver.rollback(one.tx())
    let two = begin()
    take(env, two, wants([], keys=[names[2]]))
    take(env, two, around)
    @debug.assert_eq(
      two
      .taken()
      .map(t => {
        match t {
          Key(name, _) => name
          Row(_, _, _) => "a row"
        }
      }),
      [names[2], names[0], names[1], names[3], names[4]],
    )
    let locks = two
      .tx()
      .query(
        "SELECT count(*)::bigint FROM pg_locks WHERE locktype = 'advisory' AND granted AND pid = pg_backend_pid()",
        [],
      )
    assert_true(locks[0].get_at(0) is Some(Int(5L)))
  })
}

///|
/// The same with doors. Whoever asks for a row that is not there has passed its door and holds nothing after it.
async test "postgres: of several doors those before one that is passed are tried, and those after it waited for" {
  beside("doors_around", async fn(env, begin) {
    let ids = ["gone1", "gone2", "gone3", "gone4", "gone5"]
    ids.sort_by((a, b) => small_number(a).compare(small_number(b)))
    let change = (some : Array[Int32]) => {
      wants(some.map(i => (row("A", ids[i]), Change)))
    }
    for
      case in [
        ([0], false),
        ([1], false),
        ([3], true),
        ([4], true),
        ([0, 3], false),
      ] {
      let (theirs, waits) = case
      let one = begin()
      let two = begin()
      take(env, one, change(theirs))
      take(env, two, change([2]))
      assert_true(two.rows.is_empty() && two.doors.length() == 1)
      let started = @driver.current_time_ms()
      assert_true(got(env, two, change([4, 1, 3, 0])) is Err(_))
      assert_eq(
        (theirs, @driver.current_time_ms() - started >= 250L),
        (theirs, waits),
      )
      env.driver.rollback(two.tx())
      env.driver.rollback(one.tx())
    }
    let two = begin()
    take(env, two, change([2]))
    take(env, two, change([4, 1, 3, 0]))
    assert_eq(two.doors.length(), 5)
  })
}
