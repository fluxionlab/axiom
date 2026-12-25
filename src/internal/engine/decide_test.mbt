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
    ),
    One(entity="Tag", key=Some(0), columns=["n"], as_read=[]),
    Peek(entity="Box", columns~, why="the test"),
  ])
  let go = {
    ..program.asks[0],
    rewrites: [{ entity: "Box", columns: ["note"], blind: None, }],
    refuses: [refusal("declined")],
    digests: ["mine"],
  }
  let from : @plan.FromPlan = {
    node: 0,
    rule: "Go",
    step: 0,
    branch: Decided,
    effect: 0,
  }
  {
    ..program,
    asks: [go],
    digest_keys: ["mine"],
    roots: [
      {
        root: Asked("Go"),
        nodes: [
          node("Go", Asked),
          node("Thing", Born, from~),
          node("Thing", Enters(column="state", state="New"), from~),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Box", Item("box"), Change, Total),
          lock("Box", Read(0), Share, Read, when=Rehearsed),
          lock("Box", ReadAnchor(1), Change, ReadAnchor, when=Rehearsed),
          lock("Thing", Read(1), Share, Read, when=Rehearsed),
          lock("Tag", Read(2), Share, Read, when=Rehearsed),
        ],
        keys: [
          {
            key: Of(entity="Tag", key=0, []),
            why: LookedFor,
            node: 0,
            when: Rehearsed,
            at: "the test",
          },
        ],
      },
    ],
    fingerprint: "minded",
  }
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
/// One more thing in the first box, of this size.
fn a_thing(n : Int64) -> Array[@code.Given] {
  [
    Append(
      entity="Thing",
      id=None,
      cells([
        ("box", Text("b1")),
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
            let row = port.one(0, "b2") catch {
              e =>
                match handle {
                  "let through" => raise e
                  "its own" => fail("of the application")
                  "declined" =>
                    raise @code.Declined::Declined(refusal("declined"))
                  _ => None
                }
            }
            match row {
              Some(row) if row.cells["note"] is Int(n) => a_thing(n)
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
