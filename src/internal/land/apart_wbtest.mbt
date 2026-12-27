// Rows that do not overlap, against landings written by hand: the same answer on both databases.

///|
pub struct Stay {
  room : @m.Field[Stay, String, @m.Mutable]
  bed : @m.Field[Stay, Int64?, @m.Mutable]
  from : @m.Field[Stay, @m.Time?, @m.Mutable]
  until : @m.Field[Stay, @m.Time?, @m.Mutable]
  mood : @m.Field[Stay, Mood, @m.Staged]
}

///|
let stay_pen : @m.Pen[Stay] = @m.pen(@m.name("Stay"), c => {
  room: c.mutable("room", plain),
  bed: c.mutable("bed", @m.opt(@m.int)),
  from: c.mutable("from", @m.opt(@m.time)),
  until: c.mutable("until", @m.opt(@m.time)),
  mood: c.state("mood", all=[Mood::Glad, Sad], born=[Glad]),
})

///|
let stay : @m.Entity[Stay] = stay_pen.entity()

///|
fn apart_of(
  columns : Array[String],
  code : String,
  while_? : (String, Array[String]),
) -> @plan.ApartPlan {
  {
    columns,
    from: "from",
    until: "until",
    while_,
    or_refuse: { code, status: 409, },
  }
}

///|
/// Only those that are glad count.
fn stays(
  aparts~ : Array[@plan.ApartPlan] = [
    apart_of(["room", "bed"], "bed_taken", while_=("mood", ["glad"])),
  ],
) -> @plan.Program {
  {
    ..program_of([@m.module_("stays", [stay.part()])]),
    limits: [{ ..limits("Stay", []), aparts, }],
    fingerprint: "stays",
  }
}

///|
fn moment(at : Int64?) -> @plan.Value {
  match at {
    Some(at) => Int(at)
    None => Null
  }
}

///|
/// In bed 1 of room `r`, glad, but for what is given.
fn a_stay(
  from : Int64?,
  until : Int64?,
  given~ : @plan.Cells = {},
) -> @plan.Cells {
  with_cells(
    {
      "room": Text("r"),
      "bed": Int(1L),
      "from": moment(from),
      "until": moment(until),
      "mood": Text("glad"),
    },
    given,
  )
}

///|
const TAKEN = "bed_taken at Stay.apart(room, bed)"

///|
/// Each pair in a database that is empty but for it: the first is there, and the second comes.
async fn at_each_edge(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, stays())
  let mut n = 0
  let two = async fn(a : @plan.Cells, b : @plan.Cells) {
    let mut out = []
    // Whichever of the two comes first.
    for pair in [(a, b), (b, a)] {
      n += 1
      let first = landed(driver, tables, event("a\{n}"), [
        born("Stay", "one", pair.0),
      ])
      let second = landed(driver, tables, event("b\{n}"), [
        born("Stay", "two", pair.1),
      ])
      let _ = driver.execute("DELETE FROM \"Stay\"", [])
      out = [..out, outcome(first), outcome(second)]
    }
    guard out is [x, y, z, w] && x == z && y == w else {
      fail("not the same either way: \{out.join(", ")}")
    }
    (x, y)
  }
  let plainly = a_stay(Some(10L), Some(20L))
  let cases : Array[(String, @plan.Cells, String)] = [
    ("the same", plainly, TAKEN),
    ("one within the other", a_stay(Some(12L), Some(13L)), TAKEN),
    ("one over the edge", a_stay(Some(19L), Some(30L)), TAKEN),
    ("touching", a_stay(Some(20L), Some(30L)), "done"),
    ("no end, begun before it is over", a_stay(Some(19L), None), TAKEN),
    ("no end, begun when it is over", a_stay(Some(20L), None), "done"),
    ("no beginning, over after it begins", a_stay(None, Some(11L)), TAKEN),
    ("no beginning, over when it begins", a_stay(None, Some(10L)), "done"),
    ("neither", a_stay(None, None), TAKEN),
    ("takes up nothing, within", a_stay(Some(15L), Some(15L)), "done"),
    (
      "another room",
      a_stay(Some(10L), Some(20L), given={ "room": Text("s") }),
      "done",
    ),
    (
      "another bed",
      a_stay(Some(10L), Some(20L), given={ "bed": Int(2L) }),
      "done",
    ),
    ("no bed", a_stay(Some(10L), Some(20L), given={ "bed": Null }), "done"),
    (
      "none that counts",
      a_stay(Some(10L), Some(20L), given={ "mood": Text("sad") }),
      "done",
    ),
    (
      "none that counts, over before it began",
      a_stay(Some(20L), Some(10L), given={ "mood": Text("sad") }),
      "done",
    ),
    (
      "no bed, over before it began",
      a_stay(Some(20L), Some(10L), given={ "bed": Null }),
      "done",
    ),
  ]
  for one in cases {
    assert_eq((one.0, two(plainly, one.1)), (one.0, ("done", one.2)))
  }
  let never = a_stay(None, None)
  assert_eq(two(never, never), ("done", TAKEN))
  let nothing = a_stay(Some(5L), Some(5L))
  assert_eq(two(nothing, nothing), ("done", "done"))
  assert_eq(two(nothing, never), ("done", "done"))
  let no_bed = a_stay(None, None, given={ "bed": Null })
  assert_eq(two(no_bed, no_bed), ("done", "done"))
  // The last moment there is.
  let last = a_stay(Some(9223372036854775806L), Some(9223372036854775807L))
  assert_eq(two(last, last), ("done", TAKEN))
  // One that is over before it began is none, and is refused also where it is alone.
  assert_eq(
    outcome(
      landed(driver, tables, event("back"), [
        born("Stay", "one", a_stay(Some(20L), Some(10L))),
      ]),
    ),
    TAKEN,
  )
}

///|
async test "sqlite: whether two overlap, at each edge" {
  on_sqlite(at_each_edge)
}

///|
async test "postgres: whether two overlap, at each edge" {
  on_postgres(at_each_edge)
}

///|
async fn one_dispatch_is_one(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, stays())
  let mut n = 0
  let lands = async fn(writes : Array[Write]) {
    n += 1
    outcome(landed(driver, tables, event("e\{n}"), writes))
  }
  let early = a_stay(Some(0L), Some(10L))
  let late = a_stay(Some(10L), Some(20L))
  assert_eq(lands([born("Stay", "a", early), born("Stay", "b", late)]), "done")
  // They change places: after the first is written they are in each other's way, and in the end not.
  assert_eq(
    lands([changed("Stay", "a", early, late), changed("Stay", "b", late, early)]),
    "done",
  )
  // One moves where the other still is.
  assert_eq(lands([changed("Stay", "a", late, early)]), TAKEN)
  // It gives way in the same dispatch: by going, by a state that does not count, by another bed.
  let sad : @plan.Cells = { "mood": Text("sad") }
  assert_eq(
    lands([changed("Stay", "a", late, early), changed("Stay", "b", early, sad)]),
    "done",
  )
  assert_eq(lands([born("Stay", "c", late)]), "done")
  // Back into the state that counts.
  let b = with_cells(early, sad)
  assert_eq(lands([changed("Stay", "b", b, { "mood": Text("glad") })]), TAKEN)
  assert_eq(
    lands([
      removed("Stay", "a", early),
      changed("Stay", "b", b, { "mood": Text("glad") }),
    ]),
    "done",
  )
  // Two of one dispatch are in each other's way, and nothing of it is there.
  assert_eq(
    lands([
      born("Stay", "d", a_stay(Some(30L), Some(40L))),
      born("Stay", "e", a_stay(Some(39L), None)),
    ]),
    TAKEN,
  )
  assert_eq(count_of(driver, "\"Stay\""), 2L)
}

///|
async test "sqlite: only what there is when all is written is looked at" {
  on_sqlite(one_dispatch_is_one)
}

///|
async test "postgres: only what there is when all is written is looked at" {
  on_postgres(one_dispatch_is_one)
}

///|
/// Which of the edges is gone over wrongly, for a calculation that has to be found out.
#derive(Debug)
priv enum Slip {
  Nowhere
  TouchingOverlaps
  NothingOverlaps
  NoEndIsOver
  NoBeginningIsOver
  NoBedIsABed
  EveryStateCounts
  BackwardsIsTaken
  OtherBedOverlaps
  TheLastIsToldFirst
  BackwardsIsToldLast
}

///|
/// What is told of these rows, gone through two by two: "done" where they may stand together.
fn told_of_all(
  aparts : Array[@plan.ApartPlan],
  rows : Array[@plan.Cells],
  slip : Slip,
) -> String {
  // The moments of these tests are small, so that these two are before and after all of them.
  let from = (r : @plan.Cells) => {
    match r["from"] {
      Int(n) => n
      _ => if slip is NoBeginningIsOver { 1000L } else { -1000L }
    }
  }
  let until = (r : @plan.Cells) => {
    match r["until"] {
      Int(n) => n
      _ => if slip is NoEndIsOver { -1000L } else { 1000L }
    }
  }
  let counted = (apart : @plan.ApartPlan) => {
    rows.filter(r => {
      (slip is NoBedIsABed || apart.columns.iter().all(c => !(r[c] is Null))) &&
      (
        slip is EveryStateCounts ||
        apart.while_.map_or(true, w => {
          w.1.iter().any(state => r[w.0] == Text(state))
        })
      )
    })
  }
  let goes_backwards = (apart : @plan.ApartPlan) => {
    counted(apart)
    .iter()
    .any(r => r["from"] is Int(a) && r["until"] is Int(b) && a > b)
  }
  let two_overlap = (apart : @plan.ApartPlan) => {
    let empty = (r : @plan.Cells) => from(r) >= until(r)
    let counts = counted(apart)
    for i, a in counts {
      for b in counts[i + 1:] {
        let (x, y, z, w) = (from(a), until(a), from(b), until(b))
        let overlap = if slip is TouchingOverlaps {
          !(empty(a) || empty(b)) && x <= w && z <= y
        } else if slip is NothingOverlaps {
          x < w && z < y
        } else {
          !(empty(a) || empty(b)) && x < w && z < y
        }
        if overlap &&
          apart.columns
          .iter()
          .all(c => (slip is OtherBedOverlaps && c == "bed") || a[c] == b[c]) {
          return true
        }
      }
    }
    false
  }
  let looks = match slip {
    BackwardsIsTaken => [two_overlap]
    BackwardsIsToldLast => [two_overlap, goes_backwards]
    _ => [goes_backwards, two_overlap]
  }
  for look in looks {
    for i in 0..<aparts.length() {
      let apart = if slip is TheLastIsToldFirst {
        aparts[aparts.length() - 1 - i]
      } else {
        aparts[i]
      }
      if look(apart) {
        return "\{apart.or_refuse.code} at Stay.apart(\{apart.columns.join(", ")})"
      }
    }
  }
  "done"
}

///|
/// Dispatches of a few writes each, drawn at random, of rows that several constraints are about. What
/// the database says of each, and by which of them, is what going through all rows two by two says; and
/// a calculation that is wrong at one edge is found out.
async fn as_two_by_two(driver : &@driver.DatabaseDriver) -> Unit {
  // Two that are glad in one bed break the first and the last.
  let aparts = [
    apart_of(["room", "bed"], "bed_taken", while_=("mood", ["glad"])),
    apart_of(["room"], "sad_already", while_=("mood", ["sad"])),
    apart_of(["bed", "mood"], "mood_taken"),
  ]
  let tables = opened(driver, stays(aparts~))
  let mut x = 20261226U
  let below = (n : Int32) => {
    x = x * 1664525U + 1013904223U
    ((x >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let drawn = () => {
    let moment = () => {
      if below(6) == 0 {
        @plan.Value::Null
      } else {
        Int(below(7).to_int64())
      }
    }
    let cells : @plan.Cells = {
      "room": Text(if below(4) == 0 { "s" } else { "r" }),
      "bed": match below(6) {
        0 => Null
        1 => Int(2L)
        _ => Int(1L)
      },
      "from": moment(),
      "until": moment(),
      "mood": Text(if below(4) == 0 { "sad" } else { "glad" }),
    }
    cells
  }
  let mut there : Map[String, @plan.Cells] = Map([])
  let said : Array[(Array[@plan.Cells], String)] = []
  for n in 0..<600 {
    let then = there.copy()
    let writes = []
    let touched = []
    for k in 0..<(1 + below(3)) {
      let ids = there.keys().filter(id => !touched.contains(id)).collect()
      // With more rows than a few hardly anything would be let in.
      if ids is [] || (below(3) == 0 && there.length() < 6) {
        let id = "s\{n}_\{k}"
        let now = drawn()
        writes.push(born("Stay", id, now))
        then[id] = now
      } else {
        let id = ids[below(ids.length())]
        touched.push(id)
        if below(4) == 0 {
          writes.push(removed("Stay", id, there[id]))
          then.remove(id)
        } else {
          let given = drawn()
          let one : @plan.Cells = Map([])
          for name, v in given {
            if below(2) == 0 {
              one[name] = v
            }
          }
          writes.push(changed("Stay", id, there[id], one))
          then[id] = with_cells(there[id], one)
        }
      }
    }
    let told = outcome(landed(driver, tables, event("n\{n}"), writes))
    let rows = then.values().collect()
    said.push((rows, told))
    assert_eq((n, told), (n, told_of_all(aparts, rows, Nowhere)))
    if told == "done" {
      there = then
    }
  }
  let yes = said.filter(s => s.1 == "done").length()
  assert_true(yes > 150 && yes < 450, msg="\{yes} of 600 were let in")
  for apart in aparts {
    let code = apart.or_refuse.code
    let n = said.filter(s => s.1.has_prefix(code)).length()
    assert_true(n > 20, msg="\{code} is told \{n} times")
  }
  for
    slip in [
      TouchingOverlaps,
      NothingOverlaps,
      NoEndIsOver,
      NoBeginningIsOver,
      NoBedIsABed,
      EveryStateCounts,
      BackwardsIsTaken,
      OtherBedOverlaps,
      TheLastIsToldFirst,
      BackwardsIsToldLast,
    ] {
    assert_true(
      said.iter().any(s => told_of_all(aparts, s.0, slip) != s.1),
      msg="\{Repr(slip)} is not found out",
    )
  }
}

///|
async test "sqlite: spans drawn at random stand together as two by two they may" {
  on_sqlite(as_two_by_two)
}

///|
async test "postgres: spans drawn at random stand together as two by two they may" {
  on_postgres(as_two_by_two)
}

///|
/// The last landing of a transaction, as a dispatch that is alone has it.
async fn landed_last(
  driver : &@driver.DatabaseDriver,
  tables : Tables,
  id : String,
  writes : Array[Write],
) -> String {
  try
    within(driver, tx => {
      tables.land_in(
        tx,
        {
          held: @hold.Held::none(tx),
          event: event(id),
          writes,
          personal: [],
          requests: [],
          whose: Whose::nobody(),
          erased: [],
          troubles: [],
          fired: [],
          births: Map([]),
          concludes: None,
        },
        every_lock,
        false,
        last=true,
      )
    })
  catch {
    @run.Stop::Refused(why, at~, ..) => "\{why.code} at \{at}"
    @run.Stop::Again(why) => "again: \{why}"
    @run.Stop::Broken(why) => "broken: \{why}"
    err => raise err
  } noraise {
    _ => "done"
  }
}

///|
async test "postgres: of two on two connections that would overlap one gets in" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, stays())
    for round in 0..<30 {
      let from = round.to_int64() * 100L
      let said = []
      @async.with_task_group(fn(group) {
        for who in 0..<2 {
          group.spawn_bg(async fn() {
            let row = a_stay(Some(from + who.to_int64()), Some(from + 50L))
            let mut told = "again"
            // As the engine does with whoever is told to begin again.
            for _ in 0..<5 {
              told = landed_last(driver, tables, "e\{round}_\{who}", [
                born("Stay", "s\{round}_\{who}", row),
              ])
              if !told.has_prefix("again") {
                break
              }
            }
            said.push(told)
          })
        }
      })
      said.sort()
      assert_eq(said, ["done", TAKEN])
    }
    assert_eq(count_of(driver, "\"Stay\""), 30L)
  })
}

///|
async test "postgres: one that would overlap waits for the other, and gets in if that one is undone" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, stays())
    let row = a_stay(Some(0L), None)
    let said = []
    @async.with_task_group(fn(group) {
      let there : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      group.spawn_bg(async fn() {
        within(driver, async fn(tx) {
          put(tx, tables.table("Stay"), "first", row)
          there.put(())
          @async.sleep(200)
          said.push("first is undone")
          fail("undone")
        }) catch {
          _ => ()
        }
      })
      group.spawn_bg(async fn() {
        there.get()
        said.push(
          landed_last(driver, tables, "e", [born("Stay", "second", row)]),
        )
      })
    })
    assert_eq(said, ["first is undone", "done"])
  })
}

///|
/// What opening says when the tables were made with `before` and are declared with `now`.
async fn opened_after(
  driver : &@driver.DatabaseDriver,
  before : Array[@plan.ApartPlan],
  now : Array[@plan.ApartPlan],
) -> String {
  let cap = @kernel.Cap::mint()
  let of = aparts => Tables::new(stays(aparts~), driver.dialect())
  of(before).open_in(cap, driver, false)
  let told = try of(now).open_in(cap, driver, false) catch {
    Broken(why) => why
    err => raise err
  } noraise {
    _ => "open"
  }
  for t in ["Stay", ..kernel_plans.map(p => bare(@names.kernel_table(p.table)))] {
    let _ = driver.execute("DROP TABLE \"\{t}\"", [])
  }
  told
}

///|
async fn another_constraint_is_told(driver : &@driver.DatabaseDriver) -> Unit {
  let one = apart_of(["room"], "x", while_=("mood", ["glad"]))
  assert_eq(opened_after(driver, [one], [one]), "open")
  // How it is refused is nothing the database knows of.
  assert_eq(
    opened_after(driver, [one], [
      apart_of(["room"], "y", while_=("mood", ["glad"])),
    ]),
    "open",
  )
  let missing = opened_after(driver, [], [one])
  assert_true(
    missing.contains("Stay: is declared, and not in the database: ") &&
    missing.contains("\"Stay.apart.0\""),
    msg=missing,
  )
  let too_many = opened_after(driver, [one], [])
  assert_true(
    too_many.contains("Stay: is in the database, and not declared: ") &&
    too_many.contains("\"Stay.apart.0"),
    msg=too_many,
  )
  for
    other in [
      apart_of(["room", "bed"], "x", while_=("mood", ["glad"])),
      apart_of(["room"], "x"),
      apart_of(["room"], "x", while_=("mood", ["glad", "sad"])),
      { ..one, from: "until", until: "from", },
    ] {
    let told = opened_after(driver, [one], [other])
    assert_true(
      told.contains("Stay: is declared, and not in the database: ") &&
      told.contains("\"Stay.apart.0\""),
      msg=told,
    )
  }
}

///|
async test "sqlite: another constraint than the one that is declared is told when it is opened" {
  on_sqlite(another_constraint_is_told)
}

///|
async test "postgres: another constraint than the one that is declared is told when it is opened" {
  on_postgres(another_constraint_is_told)
}

///|
/// Eleven of them on an entity whose name is as long as a name may be: each refuses by its own code,
/// though the name of the second stands within that of the last.
async fn each_by_its_own(driver : &@driver.DatabaseDriver) -> Unit {
  for name in ["Stay", "S".repeat(63)] {
    let columns = Array::makei(12, i => "c\{i}")
    let ty : @plan.TypePlan = Opt(Int)
    let program : @plan.Program = {
      ..@plan.Program::empty(),
      entities: [
        {
          name,
          columns: ["from", "until", ..columns].map(c => {
            name: c,
            ty,
            how: Mutable,
            owners: [],
            group: None,
          }),
        },
      ],
      limits: [
        {
          ..limits(name, []),
          aparts: columns.map(c => apart_of([c], "taken_\{c}")),
        },
      ],
      fingerprint: name,
    }
    let tables = opened(driver, program)
    tables.open_in(@kernel.Cap::mint(), driver, false)
    let row = (column : String, from : Int64) => {
      let out : @plan.Cells = { "from": Int(from), "until": Int(9L) }
      for c in columns {
        out[c] = if c == column { Int(1L) } else { Null }
      }
      out
    }
    for c in columns {
      assert_eq(
        outcome(
          landed(driver, tables, event("a\{c}"), [
            born(name, "a\{c}", row(c, 1L)),
          ]),
        ),
        "done",
      )
      for from in [2L, 10L] {
        assert_eq(
          outcome(
            landed(driver, tables, event("b\{c}"), [
              born(name, "b\{c}", row(c, from)),
            ]),
          ),
          "taken_\{c} at \{name}.apart(\{c})",
        )
      }
    }
    for t in [name, ..kernel_plans.map(p => bare(@names.kernel_table(p.table)))] {
      let _ = driver.execute("DROP TABLE \"\{t}\"", [])
    }
  }
}

///|
async test "sqlite: each of many refuses by its own code, whatever its name" {
  on_sqlite(each_by_its_own)
}

///|
async test "postgres: each of many refuses by its own code, whatever its name" {
  on_postgres(each_by_its_own)
}

///|
async test "sqlite: those with the same values are found by an index, from what was written" {
  on_sqlite(async fn(driver) {
    let tables = opened(driver, stays())
    let t = tables.table("Stay")
    let rows = driver.query(
      "EXPLAIN QUERY PLAN \{apart_overlaps(t, t.aparts[0], "'x', 'y'")}",
      [],
    )
    let lines = rows.map(r => {
      match r.get("detail") {
        Some(Text(line)) => line
        _ => ""
      }
    })
    assert_eq(lines.length(), 2, msg=lines.join("\n"))
    assert_true(lines[0].contains("SEARCH a USING"), msg=lines[0])
    assert_true(
      lines[1].contains("SEARCH b USING INDEX Stay.apart.0 (room=? AND bed=?"),
      msg=lines[1],
    )
  })
}

///|
async test "postgres: many open databases of their own at once, each with what it needs" {
  on_postgres(async fn(driver) {
    @async.with_task_group(fn(group) {
      for n in 0..<4 {
        group.spawn_bg(async fn() {
          let _ = driver.execute("CREATE SCHEMA s\{n}", [])
          within(driver, async fn(tx) {
            let _ = tx.execute("SET LOCAL search_path TO s\{n}", [])
            let _ = Tables::new(stays(), Postgres).make_or_look(tx)
          })
          within(driver, async fn(tx) {
            let _ = tx.execute("SET LOCAL search_path TO s\{n}", [])
            assert_true(Tables::new(stays(), Postgres).make_or_look(tx))
          })
        })
      }
    })
  })
}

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
/// One statement looks for each constraint that may be broken, whether one row is written or five hundred,
/// and none where nothing is written that has to do with it.
async fn asked_once(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(
    driver,
    stays(aparts=[
      apart_of(["room", "bed"], "bed_taken", while_=("mood", ["glad"])),
      apart_of(["room"], "sad_already", while_=("mood", ["sad"])),
      apart_of(["bed", "mood"], "mood_taken"),
    ]),
  )
  let writer = async fn(rows : Array[(@plan.Cells?, @plan.Cells)]) {
    let asked = []
    within(driver, async fn(tx) {
      let watched : &@driver.TransactionConn = { tx, asked, }
      let turned = rows.mapi((i, r) => Turned::{
        table: tables.table("Stay"),
        key: key("Stay", "s\{i}"),
        was: r.0,
        now: Some(r.1),
        adds: Map([]),
        by: { row: [], cells: Map([]), },
        changed: match r.0 {
          Some(was) =>
            tables.table("Stay").columns.filter(c => {
              !same(c.ty, was[c.name], r.1[c.name])
            })
          None => tables.table("Stay").columns
        },
      })
      ignore(Writer::{ tables, tx: watched, }.stay_apart(turned))
    })
    asked.length()
  }
  for n in [1, 10, 500] {
    let rows = Array::makei(n, i => {
      (None, a_stay(Some(i.to_int64()), Some(i.to_int64() + 1L)))
    })
    // Nobody is sad.
    assert_eq((n, writer(rows)), (n, 2))
  }
  let row = a_stay(Some(1L), Some(2L))
  assert_eq(writer([(Some(row), row)]), 0)
}

///|
async test "sqlite: one statement looks for each that may be broken, however many rows are written" {
  on_sqlite(asked_once)
}

///|
async test "postgres: one statement looks for each that may be broken, however many rows are written" {
  on_postgres(asked_once)
}

///|
/// The statements more than without the constraint: when a stay is written, put to another time, when two
/// change places, and when what is written has nothing to do with it. A lock that was foreseen goes with
/// the others that are taken in one statement; here it was not.
async fn what_it_costs(driver : &@driver.DatabaseDriver) -> Unit {
  let beside = (program : @plan.Program) => @plan.Program::{
    ..program,
    entities: [
      ..program.entities,
      ..program_of([@m.module_("boards", [board.part()])]).entities,
    ],
  }
  let program = beside(stays())
  let with_it = opened(driver, program)
  let without = Tables::new(beside(stays(aparts=[])), driver.dialect())
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    program,
    clock=() => 1L,
    blobs=None,
    settings=Map([]),
    digest_keys=Map([]),
    in_test=true,
  )
  let first = a_stay(Some(1L), Some(2L))
  let second = a_stay(Some(2L), Some(3L))
  let sad = a_stay(Some(1L), Some(2L), given={
    "mood": Text("sad"),
    "bed": Int(9L),
  })
  let sad_later = with_cells(sad, { "from": moment(Some(0L)) })
  let change = (id : String, was : @plan.Cells, now : @plan.Cells) => {
    changed("Stay", id, was, now)
  }
  let cases : Array[(String, Array[Write])] = [
    ("written", [born("Stay", "s1", first), born("Stay", "s2", second)]),
    ("put to another time", [change("s2", second, a_stay(Some(5L), Some(6L)))]),
    (
      "changed over",
      [
        change("s1", first, a_stay(Some(5L), Some(6L))),
        change("s2", a_stay(Some(5L), Some(6L)), first),
      ],
    ),
    ("no concern of it", [born("Stay", "s3", sad)]),
    ("changed, and no concern of it", [change("s3", sad, sad_later)]),
    (
      "of another entity",
      [born("Board", "b1", { "title": Text("a"), "posts": Int(0L) })],
    ),
  ]
  let count = async fn(
    tables : Tables,
    what : (String, Array[Write]),
    commits : Bool,
  ) {
    let asked = []
    within(driver, async fn(tx) {
      let watched : &@driver.TransactionConn = { tx, asked, }
      // A dispatch has asked for the schema before.
      let held = @hold.Held::none(watched, schema="here")
      if !commits {
        tx.savepoint("before")
      }
      let wanted = @hold.Wanted::new()
      if tables.wants_apart(what.1, wanted) {
        @hold.take(env, held, wanted)
      }
      ignore(
        tables.land_in(
          watched,
          {
            held,
            event: event("e \{what.0}"),
            writes: what.1,
            personal: [],
            requests: [],
            whose: Whose::nobody(),
            erased: [],
            troubles: [],
            fired: [],
            births: Map([]),
            concludes: None,
          },
          every_lock,
          false,
          last=true,
        ),
      )
      if !commits {
        tx.rollback_to_savepoint("before")
      }
    })
    asked.length()
  }
  let more = []
  for what in cases {
    let plain = count(without, what, false)
    more.push((what.0, count(with_it, what, true) - plain))
  }
  // One lock and one look, however many are written.
  let one = if driver.dialect() is Sqlite { 1 } else { 2 }
  assert_eq(more, [
    ("written", one),
    ("put to another time", one),
    ("changed over", one),
    ("no concern of it", 0),
    ("changed, and no concern of it", 0),
    ("of another entity", 0),
  ])
}

///|
async test "sqlite: what rows that do not overlap cost in statements" {
  on_sqlite(what_it_costs)
}

///|
async test "postgres: what rows that do not overlap cost in statements" {
  on_postgres(what_it_costs)
}
