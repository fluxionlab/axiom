// What a decision asks, and what comes of it when it passes over an error, asks two things at once,
// or still asks when it is over.

///|
/// The decision of the test at hand. It is looked up each time one runs.
priv struct Mind {
  mut says : async (&@code.Port, @plan.Cells) -> Array[@code.Given]
}

///|
fn Mind::codes(self : Mind) -> @code.Codes {
  Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) { (self.says)(port, told) }),
    ),
  ])
}

///|
/// A decision that reads boxes it alone can name, the things in them, and tags by their key; and
/// writes the note of a box anew. All of that is held by what it asks for.
let minded : @plan.Program = {
  let columns = ["note", "sum"]
  let program = boxes([], reads=[
    One(entity="Box", key=None, columns~, as_read=[]),
    All(
      entity="Thing",
      within="box",
      where_=None,
      may_leave_out=[],
      order=[("at", false)],
      columns=["n"],
      as_read=[],
      may_grow=None,
    ),
    One(entity="Tag", key=Some(0), columns=["n"], as_read=[]),
    Peek(entity="Box", columns~, why="the test"),
  ])
  let go = {
    ..program.asks[0],
    // The box that is named is held from the start, so that its version can be made.
    needs: [
      {
        entity: "Box",
        find: ById(
          the_box,
          missing=Some(Refuse(refusal("not_found", status=404))),
        ),
        cond: Lit(Bool(true)),
        or_refuse: refusal("never"),
        as_read: None,
      },
    ],
    rewrites: [{ entity: "Box", columns: ["note"], blind: None, }],
    refuses: [refusal("declined")],
    digests: ["mine"],
  }
  whole({ ..program, asks: [go], digest_keys: ["mine"], fingerprint: "minded", })
}

///|
/// Two boxes, a thing in the second, and a tag on it.
async fn with_mind(
  name : String,
  f : async (@engine.Engine, Faulty, Mind) -> Unit,
) -> Unit {
  let mind : Mind = { says: (_, _) => [], }
  on_each(name, minded, mind.codes(), async fn(engine, faulty) {
    for one in [("b1", 0L), ("b2", 7L)] {
      @engine.seed(
        engine,
        { entity: "Box", id: one.0, },
        cells([("sum", Int(0L)), ("note", Int(one.1)), ("state", Text("Open"))]),
      )
    }
    @engine.seed(
      engine,
      { entity: "Thing", id: "t1", },
      cells([
        ("box", Text("b2")),
        ("kind", Int(0L)),
        ("n", Int(9L)),
        ("m", Int(0L)),
        ("at", Int(1L)),
        ("state", Text("New")),
      ]),
    )
    @engine.seed(
      engine,
      { entity: "Tag", id: "g1", },
      cells([("box", Text("b2")), ("name", Int(1L)), ("n", Int(5L))]),
    )
    f(engine, faulty, mind)
  })
}

///|
let going : @run.Cause = Asked(
  interaction="Go",
  by=by_user("ann"),
  cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
  seen=Map([]),
)

///|
/// One more thing in this box, of this size.
fn a_thing(n : Int64, box~ : String = "b1") -> Array[@code.Given] {
  [
    Append(
      entity="Thing",
      id=None,
      cells([
        ("box", Text(box)),
        ("kind", Int(0L)),
        ("n", Int(n)),
        ("m", Int(0L)),
        ("at", Int(2L)),
        ("state", Text("New")),
      ]),
    ),
  ]
}

///|
/// The sizes of the things in the first box.
async fn sizes(engine : @engine.Engine) -> Array[Int64] {
  let out = rows(engine, "Thing").filter_map(r => {
    match (r.cells["box"], r.cells["n"]) {
      (Text("b1"), Int(n)) => Some(n)
      _ => None
    }
  })
  out.sort()
  out
}

///|
/// Each way there is to ask for the second box, and the number that is to come back.
fn ways() -> Array[(String, async (&@code.Port) -> Int64?, Int64)] {
  let of = (row : @plan.Stored?, column : String) => {
    match row {
      Some(row) if row.cells.get(column) is Some(Int(n)) => Some(n)
      _ => None
    }
  }
  [
    ("one", async fn(port) { of(port.one(0, "b2"), "note") }, 7L),
    (
      "many",
      async fn(port) {
        let found = port.many(0, ["b1", "b2"])
        of(found[1], "note")
      },
      7L,
    ),
    (
      "all",
      async fn(port) {
        match port.all(1, "b2", except=None) {
          [row] => of(Some(row), "n")
          _ => None
        }
      },
      9L,
    ),
    (
      "one_by",
      async fn(port) {
        of(port.one_by(2, cells([("box", Text("b2")), ("name", Int(1L))])), "n")
      },
      5L,
    ),
  ]
}

///|
async test "what a decision asks for and is not held yet is held, and it is asked again, whatever it makes of the error" {
  with_mind("mind_more", async fn(engine, faulty, mind) {
    // The snapshot fails, so that nothing is known beforehand.
    faulty.at = async fn(moment) {
      if moment is Before(sql) && sql.contains("SET TRANSACTION") {
        raise @driver.DriverError::ConnectionFailed("no snapshot")
      }
    }
    let expected : Array[Int64] = []
    for way in ways() {
      let (name, asks, n) = way
      let handles : Array[(String, async (&@code.Port) -> Array[@code.Given])] = [
        ("let through", async fn(port) { a_thing(asks(port).unwrap_or(-1L)) }),
        (
          "taken for nothing",
          async fn(port) {
            let n = asks(port) catch { _ => None }
            a_thing(n.unwrap_or(-1L))
          },
        ),
        (
          "an error of its own",
          async fn(port) {
            let n = asks(port) catch { _ => fail("of the application") }
            a_thing(n.unwrap_or(-1L))
          },
        ),
        (
          "declined",
          async fn(port) {
            let n = asks(port) catch {
              _ => raise @code.Declined::Declined(refusal("declined"))
            }
            a_thing(n.unwrap_or(-1L))
          },
        ),
      ]
      for handle in handles {
        mind.says = (port, _) => (handle.1)(port)
        let how = ends(() => ignore(@engine.dispatch(engine, going)))
        if how != "done" {
          fail("\{name}, \{handle.0}: \{how}")
        }
        expected.push(n)
        let found = sizes(engine)
        let wanted = expected.copy()
        wanted.sort()
        if found != wanted {
          fail("\{name}, \{handle.0}: \{@debug.to_string(found)}")
        }
      }
    }
  })
}

///|
async test "a statement that fails under a decision counts, whatever the decision makes of it" {
  with_mind("mind_fails", async fn(engine, faulty, mind) {
    let errors : Array[(String, @driver.DriverError)] = [
      (
        "deadlock",
        RetryableConflict(sqlstate=Some("40P01"), message="deadlock"),
      ),
      ("lost", ConnectionFailed("lost")),
      ("wrong", QueryFailed(message="wrong", sqlstate=Some("XX000"))),
    ]
    let mut inside = false
    let mut left = 0
    let mut error = errors[0].1
    faulty.at = async fn(moment) {
      if inside && left > 0 && moment is Before(_) {
        left -= 1
        raise error
      }
    }
    for one in errors {
      error = one.1
      let mut plain = ""
      for handle in ["let through", "taken for nothing", "its own", "declined"] {
        for together in [false, true] {
          mind.says = async fn(port, _) {
            inside = true
            defer {
              inside = false
            }
            // A row that is held is in hand from when it was locked: only a set still has to be asked
            // for while the decision runs.
            let found = port.all(1, "b2", except=None) catch {
              e =>
                match handle {
                  "let through" => raise e
                  "its own" => fail("of the application")
                  "declined" =>
                    raise @code.Declined::Declined(refusal("declined"))
                  _ => []
                }
            }
            match found {
              [row] if row.cells["n"] is Int(n) => a_thing(n)
              _ => a_thing(-1L)
            }
          }
          // Each time it is asked, until it is well again after a few.
          left = if one.0 == "deadlock" { 2 } else { 1000 }
          let had = sizes(engine).length()
          let how = ends(() => {
            if together {
              @engine.together(engine, within=60_000L, async fn(run) {
                ignore(@engine.step(run, going))
              })
            } else {
              ignore(@engine.dispatch(engine, going))
            }
          })
          left = 0
          let what = "\{one.0}, \{handle}, \{together}: \{how}"
          if one.0 == "deadlock" {
            if how != "done" || sizes(engine).length() != had + 1 {
              fail(what)
            }
          } else {
            if plain == "" {
              plain = how
            }
            if how != plain ||
              (!how.has_prefix("broken") && !how.has_prefix("again")) ||
              sizes(engine).length() != had {
              fail("\{what}, and not \{plain}")
            }
          }
          if sizes(engine).iter().any(n => n == -1L) {
            fail("\{what}: it went by nothing")
          }
        }
      }
    }
  })
}

///|
async test "a decision that asks for several things at once has them all, or it breaks" {
  with_mind("mind_at_once", async fn(engine, _, mind) {
    let mut each = 0
    mind.says = async fn(port, _) {
      each = 0
      @async.with_task_group(group => {
        for way in ways() {
          group.spawn_bg(async fn() {
            let (_, asks, n) = way
            if asks(port) == Some(n) {
              each += 1
            }
          })
        }
      })
      a_thing(each.to_int64())
    }
    let how = ends(() => ignore(@engine.dispatch(engine, going)))
    if how == "done" {
      assert_eq(sizes(engine), [4L])
    } else {
      assert_true(how.contains("one after the other"))
      assert_eq(sizes(engine), [])
    }
    // It does not wait for the last one. Then that had come back in time, or the dispatch breaks, or
    // the read is told that all is over; whichever, nothing was made of half an answer.
    let mut late = ""
    let how = ends(() => {
      @async.with_task_group(group => {
        mind.says = async fn(port, _) {
          group.spawn_bg(async fn() {
            late = try {
              match port.one(0, "b2") {
                Some(row) if row.cells["note"] == Int(7L) => "7"
                _ => "half an answer"
              }
            } catch {
              @run.Stop::Broken(why) => why
              _ => "again"
            }
          })
          @async.pause()
          a_thing(1L)
        }
        ignore(@engine.dispatch(engine, going))
      })
    })
    if how == "done" {
      if !(late is ("7" | "again") || late.contains("is over")) {
        fail(late)
      }
    } else if !(how.contains("still under way") || how.contains("cut off")) {
      fail(how)
    }
  })
}

///|
async test "a decision that is over is told nothing any more" {
  with_mind("mind_over", async fn(engine, _, mind) {
    let kept : Array[&@code.Port] = []
    mind.says = async fn(port, _) {
      kept.push(port)
      a_thing(1L)
    }
    let asks = async fn() {
      let port = kept[kept.length() - 1]
      let ways : Array[(String, async () -> Unit)] = [
        ("one", async fn() { ignore(port.one(0, "b2")) }),
        ("many", async fn() { ignore(port.many(0, ["b2"])) }),
        ("many of none", async fn() { ignore(port.many(0, [])) }),
        (
          "one_by",
          async fn() {
            ignore(
              port.one_by(2, cells([("box", Text("b2")), ("name", Int(1L))])),
            )
          },
        ),
        ("all", async fn() { ignore(port.all(1, "b2", except=None)) }),
        ("peek", async fn() { ignore(port.peek(3, "b2")) }),
        ("old", async fn() { ignore(port.old(0, "b2")) }),
        ("caller", async fn() { ignore(port.caller("User")) }),
        ("now", async fn() { ignore(port.now()) }),
        ("received", async fn() { ignore(port.received()) }),
        ("digest", async fn() { ignore(port.digest("mine", "x")) }),
        ("number", async fn() { ignore(port.number("Thing")) }),
        (
          "random_code",
          async fn() { ignore(port.random_code(length=4, among="ab")) },
        ),
      ]
      for way in ways {
        let how = ends(way.1)
        if !how.contains("is over") {
          fail("\{way.0}: \{how}")
        }
      }
    }
    ignore(@engine.dispatch(engine, going))
    asks()
    // Also while the transaction it was in goes on.
    @engine.together(engine, within=60_000L, async fn(run) {
      ignore(@engine.step(run, going))
      asks()
      // Nothing of that is held against the next one.
      ignore(@engine.step(run, going))
    })
    assert_eq(sizes(engine).length(), 3)
  })
}

///|
async test "what a decision is given is its own" {
  with_mind("mind_own", async fn(engine, _, mind) {
    mind.says = async fn(port, told) {
      guard port.one(0, "b2") is Some(first) &&
        port.old(0, "b1") is Some(old) &&
        port.all(1, "b2", except=None) is [thing] else {
        fail("they are there")
      }
      first.cells["note"] = Int(100L)
      old.cells["note"] = Int(100L)
      thing.cells["n"] = Int(100L)
      told["x"] = Int(100L)
      guard port.one(0, "b2") is Some(again) &&
        port.old(0, "b1") is Some(old) &&
        port.all(1, "b2", except=None) is [thing] &&
        again.cells["note"] is Int(a) &&
        old.cells["note"] is Int(b) &&
        thing.cells["n"] is Int(c) else {
        fail("they are still there")
      }
      a_thing(a + b + c)
    }
    ignore(@engine.dispatch(engine, going))
    assert_eq(sizes(engine), [16L])
    assert_eq(rows(engine, "Box").map(r => r.cells["note"]), [Int(0L), Int(7L)])
  })
}

///|
async test "a decision has only what it has said it asks for, and hands over only what it has said" {
  with_mind("mind_said", async fn(engine, _, mind) {
    mind.says = async fn(port, _) {
      guard port.one(0, "b2") is Some(row) else { fail("it is there") }
      a_thing(row.cells.length().to_int64())
    }
    ignore(@engine.dispatch(engine, going))
    assert_eq(sizes(engine), [2L])
    let refuses = async fn(
      name : String,
      gives : async (&@code.Port) -> Array[@code.Given],
      says : String,
    ) {
      mind.says = (port, _) => gives(port)
      let had = (count(engine, "Thing"), events(engine))
      let how = ends(() => ignore(@engine.dispatch(engine, going)))
      if !(how.has_prefix("broken") && how.contains(says)) {
        fail("\{name}: \{how}")
      }
      assert_eq((count(engine, "Thing"), events(engine)), had)
    }
    let with_ = (more : Array[(String, @plan.Value)]) => {
      guard a_thing(1L) is [Append(entity~, id~, told)] else { return [] }
      let told = told.copy()
      for one in more {
        told[one.0] = one.1
      }
      [@code.Given::Append(entity~, id~, told)]
    }
    let without = (name : String) => {
      guard a_thing(1L) is [Append(entity~, id~, told)] else { return [] }
      let told = told.copy()
      told.remove(name)
      [@code.Given::Append(entity~, id~, told)]
    }
    refuses(
      "a read there is not",
      async fn(port) {
        ignore(port.one(9, "b2"))
        []
      },
      "has no read 9",
    )
    refuses(
      "a set as a row",
      async fn(port) {
        ignore(port.one(1, "b2"))
        []
      },
      "is not of one row",
    )
    refuses(
      "a row of another kind",
      _ => {
        [
          Append(
            entity="Tag",
            id=None,
            cells([("box", Text("b1")), ("name", Int(3L)), ("n", Int(1L))]),
          ),
        ]
      },
      "has not said that it adds a Tag",
    )
    refuses("a column there is not", _ => with_([("size", Int(1L))]), "size")
    refuses("a column that is left out", _ => without("n"), "n is not given")
    refuses("a column that is empty", _ => with_([("n", Null)]), "n is empty")
    refuses(
      "an id of its own",
      _ => {
        guard a_thing(1L) is [Append(entity~, id=_, told)] else { return [] }
        [Append(entity~, id=Some("mine"), told)]
      },
      "under an id it was not given",
    )
    refuses(
      "an id that is not used",
      async fn(port) {
        ignore(port.number("Thing"))
        a_thing(1L)
      },
      "has not handed over that one row",
    )
    refuses(
      "a refusal it has not said",
      _ => raise @code.Declined::Declined(refusal("else")),
      "has not said that it refuses with else",
    )
    refuses(
      "a rewrite nobody writes",
      async fn(port) {
        guard port.old(0, "b1") is Some(old) else { fail("it is there") }
        [
          Version(
            rewrite=0,
            id="b1",
            version=old.version,
            cells([("note", Int(1L))]),
          ),
        ]
      },
      "",
    )
    mind.says = (_, _) => raise @code.Declined::Declined(refusal("declined"))
    assert_eq(ends(() => ignore(@engine.dispatch(engine, going))), "declined")
  })
}

///|
/// The decision asked for by the one who names this box, by itself or in a transaction of the application.
async fn decides(engine : @engine.Engine, box : String, shared : Bool) -> Unit {
  let cause : @run.Cause = Asked(
    interaction="Go",
    by=by_user("ann"),
    cells=Map([("box", Text(box)), ("x", Int(2L)), ("y", Int(3L))]),
    seen=Map([]),
  )
  if shared {
    @engine.together(engine, within=60_000L, async fn(run) {
      ignore(@engine.step(run, cause))
    })
  } else {
    ignore(@engine.dispatch(engine, cause))
  }
}

///|
/// The snapshot fails, so that a decision has to hold for itself what it asks for.
fn no_snapshot(moment : Moment) -> Unit raise {
  if moment is Before(sql) && sql.contains("SET TRANSACTION") {
    raise @driver.DriverError::ConnectionFailed("no snapshot")
  }
}

///|
fn begins(moment : Moment) -> Bool {
  moment is Before(sql) && sql.contains("set_config('jit'")
}

///|
async fn more_boxes(engine : @engine.Engine, ids : Array[String]) -> Unit {
  for id in ids {
    @engine.seed(
      engine,
      { entity: "Box", id, },
      cells([("sum", Int(0L)), ("note", Int(1L)), ("state", Text("Open"))]),
    )
  }
}

///|
async test "a decision that asks for one row after the other goes on, whether it was tried before or not" {
  with_mind("mind_each", async fn(engine, faulty, mind) {
    let ids = Array::makei(20, i => "c\{100 + i}")
    more_boxes(engine, ids)
    for shared in [false, true] {
      let took = []
      for many in [1, 10, 20] {
        let mut sent = 0
        let mut begun = 0
        faulty.at = async fn(moment) {
          if begins(moment) {
            begun += 1
          }
          if moment is Before(_) {
            sent += 1
          }
          no_snapshot(moment)
        }
        mind.says = async fn(port, _) {
          let mut sum = 0L
          for id in ids[:many] {
            guard port.one(0, id) is Some(row) && row.cells["note"] is Int(n) else {
              fail("it is there")
            }
            sum += n
          }
          a_thing(sum)
        }
        decides(engine, "b1", shared)
        assert_true(sizes(engine).contains(many.to_int64()))
        if engine.env.driver.dialect() is Postgres {
          assert_eq(begun, 1)
        }
        took.push(sent)
      }
      assert_eq(took[2] - took[1], (took[1] - took[0]) / 9 * 10)
    }
  })
}

///|
/// Each puts a thing into its own box, and in it how many there are in all of them, and one. They ask for the
/// boxes in opposite orders, and neither goes on before the other has asked for its first. Done one after the
/// other in whatever order, no number comes twice.
async test "postgres: two that ask for the same in opposite orders, over and over" {
  with_mind("mind_crossed", async fn(engine, faulty, mind) {
    guard engine.env.driver.dialect() is Postgres else { return }
    more_boxes(engine, ["b3", "b4"])
    let there : Map[String, Unit] = Map([])
    let mut begun = 0
    let mut tried_before = false
    faulty.at = async fn(moment) {
      if begins(moment) {
        begun += 1
      }
      if !tried_before {
        no_snapshot(moment)
      }
    }
    mind.says = async fn(port, told) {
      guard told["box"] is Text(mine) else { fail("a box is named") }
      let boxes = ["b1", "b2", "b3", "b4"]
      if mine != "b1" {
        boxes.rev_in_place()
      }
      let mut all = 0
      for i, box in boxes {
        all += port.all(1, box, except=None).length()
        if i == 0 {
          there[mine] = ()
          for n = 0; there.length() < 2; n = n + 1 {
            guard n < 2000 else { fail("the other does not come") }
            @async.sleep(5)
          }
        }
      }
      a_thing(all.to_int64() + 1L, box=mine)
    }
    let mut done = 0
    for way in [(false, false), (false, true), (true, false)] {
      let (shared, tried) = way
      tried_before = tried
      begun = 0
      for _ in 0..<20 {
        there.clear()
        @async.with_task_group(group => {
          for box in ["b1", "b2"] {
            group.spawn_bg(() => decides(engine, box, shared))
          }
        })
        done += 2
      }
      // One of the two cannot have what the other holds, and begins again. It does so once more where the other
      // commits just between its first look and its locks.
      let again = begun - 40
      assert_true(again <= 40 && (tried || again >= 20))
    }
    let numbers = rows(engine, "Thing").filter_map(row => {
      match row.cells["n"] {
        Int(n) if row.key.id != "t1" => Some(n)
        _ => None
      }
    })
    numbers.sort()
    assert_eq(numbers, Array::makei(done, i => i.to_int64() + 2L))
    let found = engine.env.driver.query(
      "SELECT deadlocks::bigint FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    assert_eq(found[0].get_at(0), Some(Int(0L)))
  })
}

///|
/// After each statement of the decision in its turn somebody else changes what is asked for, if he can: he cannot
/// once it is held.
async test "postgres: what was read before it was held, and has changed since, counts as it is now" {
  with_mind("mind_changed", async fn(engine, faulty, mind) {
    guard engine.env.driver.dialect() is Postgres else { return }
    let of : Map[String, (String, String, String)] = Map([
      ("one", ("Box", "b2", "note")),
      ("many", ("Box", "b2", "note")),
      ("all", ("Thing", "t1", "n")),
      ("one_by", ("Tag", "g1", "n")),
    ])
    let puts = async fn(name : String, n : Int64) -> Bool {
      let (entity, id, column) = of[name]
      let tx = faulty.under.begin_transaction(ReadCommitted)
      try {
        ignore(tx.execute("SET LOCAL lock_timeout = '50ms'", []))
        ignore(
          tx.execute(
            "UPDATE \"\{entity}\" SET \"\{column}\" = \{n} WHERE \"id\" = '\{id}'",
            [],
          ),
        )
        faulty.under.commit(tx)
        true
      } catch {
        _ => {
          faulty.under.rollback(tx)
          false
        }
      }
    }
    let sum = async fn() { sizes(engine).iter().fold(init=0L, (a, b) => a + b) }
    let changed_for : Map[String, Int32] = Map([])
    for shared in [false, true] {
      for way in ways() {
        let (name, asks, n) = way
        for k = 0; ; k = k + 1 {
          assert_true(puts(name, n))
          let mut inside = false
          let mut nth = 0
          let mut came = false
          let mut changed = false
          faulty.at = async fn(moment) {
            no_snapshot(moment)
            if inside && moment is After(_) {
              if nth == k && !came {
                came = true
                changed = puts(name, n + 100L)
              }
              nth += 1
            }
          }
          mind.says = async fn(port, _) {
            inside = true
            defer {
              inside = false
            }
            a_thing(asks(port).unwrap_or(-1L))
          }
          let had = sum()
          decides(engine, "b1", shared)
          let went_by = sum() - had
          if went_by != (if changed { n + 100L } else { n }) {
            fail(
              "\{name}, shared \{shared}, after \{k}, changed \{changed}: it went by \{went_by}",
            )
          }
          if changed {
            let at = "\{name}, shared \{shared}"
            changed_for[at] = changed_for.get(at).unwrap_or(0) + 1
          }
          if !came {
            break
          }
        }
      }
    }
    assert_true(changed_for.length() > 0)
  })
}

///|
async test "sqlite: from before the first question of a decision nobody else can write" {
  // Among what is built, so that no other checkout has the same.
  let path = "_build/axiom_test_decides.db"
  let mine = @driver.SqliteDriver::open(path)
  let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open(path)
  // Whatever an earlier run has left.
  let under : &@driver.DatabaseDriver = mine
  ignore(under.execute("PRAGMA foreign_keys = OFF", []))
  for
    row in under.query(
      "SELECT \"name\" FROM \"sqlite_master\" WHERE \"type\" = 'table'",
      [],
    ) {
    if row.get_at(0) is Some(Text(name)) && !name.has_prefix("sqlite_") {
      ignore(under.execute("DROP TABLE \"\{name}\"", []))
    }
  }
  ignore(under.execute("PRAGMA foreign_keys = ON", []))
  ignore(other.query("PRAGMA busy_timeout = 0", []))
  let mind : Mind = { says: (_, _) => [], }
  let engine = over(Faulty::over(mine), minded, mind.codes())
  more_boxes(engine, ["b1", "b2"])
  let writes = async fn() -> Bool {
    try {
      ignore(
        other.execute(
          "UPDATE \"Box\" SET \"note\" = \"note\" + 1 WHERE \"id\" = 'b2'",
          [],
        ),
      )
      true
    } catch {
      _ => false
    }
  }
  for shared in [false, true] {
    let could = []
    mind.says = async fn(port, _) {
      let mut last = 0L
      for id in ["b1", "b2", "b1", "b2"] {
        could.push(writes())
        guard port.one(0, id) is Some(row) && row.cells["note"] is Int(n) else {
          fail("it is there")
        }
        last = n
      }
      could.push(writes())
      a_thing(last)
    }
    decides(engine, "b1", shared)
    assert_true(could is [_, ..] && !could.contains(true))
    // It is only held up as long as that goes on.
    assert_true(writes())
  }
  assert_eq(sizes(engine), [1L, 2L])
  other.close()
  under.close()
}
