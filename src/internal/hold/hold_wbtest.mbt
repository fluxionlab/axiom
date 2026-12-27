///|
let free : @run.Probe = {
  at: _ => (),
  leaves_out: _ => false,
  unchecked: false,
}

///|
/// `A` stands behind both doors, `B` behind none. With somebody beside it, everything is taken one by
/// one; without, as it is done outside of tests, many at once.
fn env_of(
  driver : &@driver.DatabaseDriver,
  probe? : @run.Probe,
) -> @run.Env raise {
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    {
      ..@plan.Program::empty(),
      doors: [{ entity: "A", key: true, share: true, }],
    },
    clock=() => 0L,
    blobs=None,
    settings=Map([]),
    digest_keys=Map([]),
    in_test=true,
  )
  if probe is Some(probe) {
    env.probed(probe)
  } else {
    env
  }
}

///|
let some : @plan.Spot = Row(Asked("DoIt"), 0)

///|
let other : @plan.Spot = Row(Asked("DoIt"), 1)

///|
fn row(entity : String, id : String) -> @plan.RowKey {
  { entity, id, }
}

///|
fn wants(
  rows : Array[(@plan.RowKey, @plan.Strength)],
  keys~ : Array[String] = [],
  firsts~ : Array[String] = [],
) -> Wanted {
  let out = Wanted::new()
  for one in rows {
    out.row(one.0, one.1, some)
  }
  keys.each(k => out.key(k, some))
  firsts.each(k => out.first(k, some))
  out
}

///|
async fn filled(driver : &@driver.DatabaseDriver) -> Unit {
  for entity in ["A", "B"] {
    ignore(
      driver.execute("CREATE TABLE \"\{entity}\" (\"id\" TEXT PRIMARY KEY)", []),
    )
    for id in ["1", "2", "3", "r50007", "r102831"] {
      ignore(driver.execute("INSERT INTO \"\{entity}\" VALUES ('\{id}')", []))
    }
  }
}

///|
/// Whether it was got: at once, or within the time a statement may wait here. `Err` says why not.
async fn got(
  env : @run.Env,
  held : Held,
  wanted : Wanted,
) -> Result[Unit, String] {
  Ok(take(env, held, wanted)) catch {
    @run.Stop::Again(why) => Err(why)
    e => raise e
  }
}

///|
/// Transactions beside each other, each rolled back in the end. A statement waits 300 ms at most. All of
/// it once one by one, and once many at a time.
async fn beside(
  name : String,
  f : async (@run.Env, async () -> Held) -> Unit,
) -> Unit {
  beside_with(name + "_one", driver => env_of(driver, probe=free), f)
  beside_with(name + "_many", driver => env_of(driver), f)
}

///|
async fn beside_with(
  name : String,
  env : (&@driver.DatabaseDriver) -> @run.Env raise,
  f : async (@run.Env, async () -> Held) -> Unit,
) -> Unit {
  @driver.with_isolated_pg_db("hold_" + name, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    filled(driver)
    let open = []
    let begin = async fn() {
      let tx = driver.begin_transaction(ReadCommitted)
      open.push(tx)
      ignore(tx.execute("SET LOCAL lock_timeout = '300ms'", []))
      Held::none(tx)
    }
    let ended : Result[Unit, Error] = Ok(f(env(driver), begin)) catch {
      e => Err(e)
    }
    for tx in open {
      driver.rollback(tx) catch {
        _ => ()
      }
    }
    match ended {
      Ok(_) => ()
      Err(e) => raise e
    }
  })
}

///|
let all : Array[@plan.Strength] = [KeyShare, Share, Change, Strong]

///|
fn go_together(a : @plan.Strength, b : @plan.Strength) -> Bool {
  match (a, b) {
    (KeyShare, Strong) | (Strong, KeyShare) => false
    (KeyShare, _) | (_, KeyShare) => true
    (Share, Share) => true
    _ => false
  }
}

///|
async test "postgres: which strengths go together" {
  beside("strengths", async fn(env, begin) {
    for a in all {
      for b in all {
        let one = begin()
        let two = begin()
        assert_true(got(env, one, wants([(row("B", "1"), a)])) is Ok(_))
        let together = got(env, two, wants([(row("B", "1"), b)])) is Ok(_)
        @debug.assert_eq((a, b, together), (a, b, go_together(a, b)))
        env.driver.rollback(one.tx())
        env.driver.rollback(two.tx())
      }
    }
  })
}

///|
async test "postgres: of several rows taken at once each is held as strongly as it is wanted" {
  beside("each_as_wanted", async fn(env, begin) {
    for a in all {
      for b in all {
        guard a != b else { continue }
        let one = begin()
        let rows = [(row("B", "1"), a), (row("B", "2"), b)]
        assert_true(got(env, one, wants(rows)) is Ok(_))
        for held in rows {
          for wanted in all {
            let two = begin()
            ignore(two.tx().execute("SET LOCAL lock_timeout = '30ms'", []))
            let together = got(env, two, wants([(held.0, wanted)])) is Ok(_)
            @debug.assert_eq(
              (a, b, held.0.id, wanted, together),
              (a, b, held.0.id, wanted, go_together(held.1, wanted)),
            )
            env.driver.rollback(two.tx())
          }
        }
        env.driver.rollback(one.tx())
      }
    }
  })
}

///|
async test "postgres: everything is taken in one order, however it was asked" {
  @driver.with_isolated_pg_db("hold_order", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    filled(driver)
    let seen : Array[String] = []
    let passed = Ref(0)
    let probe : @run.Probe = {
      ..free,
      at: point => {
        match point {
          BeforeDoor(row) => seen.push("door \{row.entity} \{row.id}")
          AfterDoor(_) => passed.val += 1
          BeforeKey(name, _) => seen.push("key \{name}")
          BeforeRow(row, _, _) => seen.push("row \{row.entity} \{row.id}")
          _ => ()
        }
      },
    }
    let env = env_of(driver, probe~)
    let rows = [
      (row("B", "1"), @plan.Strength::Change),
      (row("A", "3"), Change),
      (row("B", "gone"), Change),
      (row("A", "10"), Change),
      (row("A", "1"), Change),
      (row("A", "2"), KeyShare),
    ]
    let keys = ["k1", "k2", "k3", "k4"]
    let orders = []
    for turned in [false, true] {
      seen.clear()
      let (rows, keys) = if turned {
        (rows.rev(), keys.rev())
      } else {
        (rows, keys)
      }
      @driver.with_transaction(env.cap, driver, async fn(tx) {
        let held = Held::none(tx)
        take(env, held, wants(rows, keys~, firsts=["once"]))
        // What is not there is not held, and a key is held by its name.
        assert_true(held.row(row("B", "gone")) is None)
        assert_true(held.missed(row("B", "gone")))
        assert_true(held.row(row("A", "2")) is Some(KeyShare))
        assert_true(held.key("k3") && held.key("once") && !held.key("k5"))
        @debug.assert_eq(held.count(), 9)
      })
      orders.push(seen.copy())
    }
    @debug.assert_eq(orders[0], orders[1])
    assert_eq(passed.val, 8)
    // The doors stand in the order of their numbers, not in that of the rows.
    let doors = orders[0].filter(s => s.has_prefix("door"))
    assert_eq(doors.length(), 4)
    let numbers = (which : String, id : String) => {
      (small_number("public \{which} A"), small_number(id))
    }
    let right = [
      (numbers("share", "3"), "door A 3"),
      (numbers("share", "10"), "door A 10"),
      (numbers("share", "1"), "door A 1"),
      (numbers("key", "2"), "door A 2"),
    ]
    right.sort_by((a, b) => a.0.compare(b.0))
    assert_eq(doors, right.map(x => x.1))
    assert_true(
      right.map(x => x.1) != ["door A 1", "door A 10", "door A 2", "door A 3"],
    )
    assert_eq(orders[0][0], "key once")
    assert_eq(
      orders[0].map(s => s[:4].to_owned()).join(""),
      "key " + "door".repeat(4) + "key ".repeat(4) + "row ".repeat(6),
    )
    assert_eq(
      orders[0][9:].to_owned().join(", "),
      "row A 1, row A 10, row A 2, row A 3, row B 1, row B gone",
    )
  })
}

///|
async test "postgres: what comes later is waited for, what comes before is tried once" {
  beside("late", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(env, one, wants([(row("B", "2"), Change)]))
    // Two has nothing yet, so it waits, and is told that the time is over.
    let started = @driver.current_time_ms()
    assert_true(got(env, two, wants([(row("B", "2"), Change)])) is Err(_))
    assert_true(@driver.current_time_ms() - started >= 250L)
    env.driver.rollback(two.tx())
    let two = begin()
    take(env, two, wants([(row("B", "3"), Change)]))
    let started = @driver.current_time_ms()
    assert_true(got(env, two, wants([(row("B", "2"), Change)])) is Err(_))
    assert_true(@driver.current_time_ms() - started < 250L)
    // The next attempt knows of both.
    let three = begin()
    env.driver.rollback(two.tx())
    env.driver.rollback(one.tx())
    take(env, three, two.known())
    assert_true(three.row(row("B", "2")) is Some(Change))
    assert_true(three.row(row("B", "3")) is Some(Change))
    // Nobody in the way: what comes before is got as well.
    take(env, three, wants([(row("B", "1"), Change)], keys=["late"]))
    assert_true(three.key("late"))
    @debug.assert_eq(three.taken().map(t => t is Row({ id: "1", .. }, _, _)), [
      false, false, false, true,
    ])
  })
}

///|
async test "postgres: a row held weakly is tried once for more" {
  beside("more", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(env, one, wants([(row("B", "1"), Share)]))
    take(env, two, wants([(row("B", "1"), Share)]))
    let started = @driver.current_time_ms()
    assert_true(got(env, one, wants([(row("B", "1"), Change)])) is Err(_))
    assert_true(@driver.current_time_ms() - started < 250L)
    env.driver.rollback(one.tx())
    take(env, two, wants([(row("B", "1"), Change)]))
    assert_true(two.row(row("B", "1")) is Some(Change))
    // Less than what is held is no new lock, and does not make it less.
    let before = two.count()
    take(env, two, wants([(row("B", "1"), KeyShare)]))
    assert_eq(two.count(), before)
    assert_true(two.row(row("B", "1")) is Some(Change))
  })
}

///|
async test "postgres: a key is held by one alone, before and after rows" {
  beside("keys", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(env, one, wants([], keys=["k"], firsts=["f"]))
    let started = @driver.current_time_ms()
    assert_true(got(env, two, wants([], keys=["k"])) is Err(_))
    assert_true(@driver.current_time_ms() - started >= 250L)
    env.driver.rollback(two.tx())
    let two = begin()
    assert_true(got(env, two, wants([], firsts=["f"])) is Err(_))
    env.driver.rollback(two.tx())
    let two = begin()
    take(env, two, wants([(row("B", "1"), KeyShare)]))
    let started = @driver.current_time_ms()
    assert_true(got(env, two, wants([], keys=["k"])) is Err(_))
    assert_true(@driver.current_time_ms() - started < 250L)
  })
}

///|
/// One holds a row weakly, another waits to have it for himself, a third wants it weakly too.
/// Whether the third gets it although the second was there before him.
async fn overtaken(
  name : String,
  entity : String,
  weak : @plan.Strength,
  strong : @plan.Strength,
  probe? : @run.Probe,
) -> Bool {
  @driver.with_isolated_pg_db("hold_door_" + name, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    filled(driver)
    let env = env_of(driver, probe?)
    let one = driver.begin_transaction(ReadCommitted)
    let two = driver.begin_transaction(ReadCommitted)
    let three = driver.begin_transaction(ReadCommitted)
    ignore(three.execute("SET LOCAL lock_timeout = '300ms'", []))
    take(env, Held::none(one), wants([(row(entity, "1"), weak)]))
    let third_got = Ref(false)
    @async.with_task_group(async fn(group) {
      let waits = group.spawn(async fn() {
        take(env, Held::none(two), wants([(row(entity, "1"), strong)]))
      })
      waiting(driver, 1L)
      let third = got(env, Held::none(three), wants([(row(entity, "1"), weak)]))
      driver.rollback(three)
      driver.rollback(one)
      waits.wait()
      third_got.val = third is Ok(_)
    })
    driver.rollback(two)
    third_got.val
  })
}

///|
/// Returns when so many statements of this database wait for a lock.
async fn waiting(driver : &@driver.DatabaseDriver, count : Int64) -> Unit {
  for _ in 0..<200 {
    let rows = driver.query(
      "SELECT count(DISTINCT l.pid)::bigint FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
      [],
    )
    if rows[0].get_at(0) is Some(Int(n)) && n >= count {
      return
    }
    @async.sleep(10)
  }
  fail("nobody waits")
}

///|
async test "postgres: whoever wants a row for himself is not overtaken at a door" {
  let ways : Array[@run.Probe?] = [Some(free), None]
  for probe in ways {
    assert_false(overtaken("share", "A", Share, Change, probe?))
    assert_false(overtaken("key", "A", KeyShare, Strong, probe?))
    // Without a door he is: this is what the doors are for.
    assert_true(overtaken("none_share", "B", Share, Change, probe?))
    assert_true(overtaken("none_key", "B", KeyShare, Strong, probe?))
  }
}

///|
async test "postgres: who does not stand in the way passes both doors" {
  beside("both", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(env, one, wants([(row("A", "1"), KeyShare)]))
    take(env, two, wants([(row("A", "1"), Change)]))
  })
}

///|
async test "postgres: those who want the same weakly pass a door together" {
  for how in [@plan.Strength::KeyShare, Share] {
    beside("together", async fn(env, begin) {
      let one = begin()
      let two = begin()
      take(env, one, wants([(row("A", "1"), how), (row("A", "2"), how)]))
      take(env, two, wants([(row("A", "1"), how), (row("A", "2"), how)]))
    })
  }
}

///|
async test "postgres: a door is tried once by whoever holds what comes after it" {
  beside("door_late", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(env, one, wants([(row("A", "1"), Change)]))
    take(env, two, wants([(row("B", "1"), Change)]))
    let started = @driver.current_time_ms()
    assert_true(got(env, two, wants([(row("A", "1"), Share)])) is Err(_))
    assert_true(@driver.current_time_ms() - started < 250L)
  })
}

///|
async test "postgres: two rows with one door between them" {
  beside("one_door", async fn(env, begin) {
    // The numbers of these two ids are the same.
    assert_eq(small_number("r50007"), small_number("r102831"))
    let one = begin()
    let two = begin()
    let mixed = wants([
      (row("A", "r50007"), Change),
      (row("A", "r102831"), Share),
    ])
    take(env, one, mixed)
    assert_true(one.doors.length() == 1)
    // It is passed alone, though the last of them would have shared it.
    assert_true(got(env, two, wants([(row("A", "r102831"), Share)])) is Err(_))
  })
  // The same where it is the last one that would share it.
  beside("one_door_turned", async fn(env, begin) {
    let one = begin()
    let two = begin()
    take(
      env,
      one,
      wants([(row("A", "r102831"), Change), (row("A", "r50007"), Share)]),
    )
    assert_true(got(env, two, wants([(row("A", "r50007"), Share)])) is Err(_))
  })
}

///|
async test "postgres: what is left out is not held either" {
  @driver.with_isolated_pg_db("hold_out", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    filled(driver)
    let doors = Ref(0)
    let env = env_of(driver, probe={
      ..free,
      at: point => if point is BeforeDoor(_) { doors.val += 1 },
      leaves_out: spot => spot == other || spot is Doors(_),
    })
    @driver.with_transaction(env.cap, driver, async fn(tx) {
      let held = Held::none(tx)
      let wanted = wants([(row("A", "1"), KeyShare), (row("A", "2"), Change)], keys=[
        "k", "l",
      ])
      wanted.row(row("A", "1"), Strong, other)
      wanted.key("k", other)
      wanted.key("m", other)
      wanted.row(row("A", "3"), Strong, other)
      take(env, held, wanted)
      assert_true(held.row(row("A", "1")) is Some(KeyShare))
      assert_true(held.row(row("A", "2")) is Some(Change))
      assert_true(held.row(row("A", "3")) is None)
      assert_true(held.key("k") && held.key("l") && !held.key("m"))
      assert_eq(doors.val, 0)
    })
  })
}

///|
async test "sqlite: nothing is locked, and what would be is written down" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  filled(driver)
  let env = env_of(driver)
  @driver.with_transaction(env.cap, driver, async fn(tx) {
    let held = Held::none(tx)
    let wanted = wants(
      [
        (row("B", "gone"), Change),
        (row("A", "1"), Share),
        (row("A", "1"), Change),
      ],
      keys=["k"],
    )
    wanted.row(row("A", "1"), KeyShare, other)
    wanted.row(row("B", "1"), KeyShare, some)
    wanted.row(row("B", "1"), Strong, other)
    take(env, held, wanted)
    // As strongly as the strongest of those who want it.
    @debug.assert_eq(held.taken(), [
      Key("k", [some]),
      Row(row("A", "1"), Change, [some, other]),
      Row(row("B", "1"), Strong, [some, other]),
    ])
    assert_true(held.missed(row("B", "gone")))
    // Somebody has put it there since.
    ignore(tx.execute("INSERT INTO \"B\" VALUES ('gone')", []))
    take(env, held, wanted)
    assert_true(held.row(row("B", "gone")) is Some(Change))
    assert_false(held.missed(row("B", "gone")))
  })
}

///|
async test "postgres: two applications in two schemas do not wait for each other" {
  beside("schemas", async fn(env, begin) {
    let there = async fn(schema : String?) -> Held {
      let held = begin()
      if schema is Some(schema) {
        ignore(held.tx().execute("CREATE SCHEMA \"\{schema}\"", []))
        ignore(held.tx().execute("SET LOCAL search_path = '\{schema}'", []))
        ignore(
          held.tx().execute("CREATE TABLE \"A\" (\"id\" TEXT PRIMARY KEY)", []),
        )
        ignore(held.tx().execute("INSERT INTO \"A\" VALUES ('1')", []))
      }
      held
    }
    let all = () => wants([(row("A", "1"), Strong)], keys=["k"], firsts=["o"])
    take(env, there(None), all())
    assert_true(got(env, there(Some("elsewhere")), all()) is Ok(_))
    // In one schema they do wait.
    assert_true(got(env, there(None), wants([], firsts=["o"])) is Err(_))
  })
}
