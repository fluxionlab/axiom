// What is told where something goes wrong: which place it was and never a value, whoever raises the
// error and whatever stands in it. And nothing of that dispatch is there afterwards.

///|
priv suberror Loud {
  Loud(String)
}

///|
/// A dispatch in which the application has a word at every place it can have one: it decides, it
/// judges, a record is made of it.
let everywhere_code : @plan.Program = {
  let n = cell(Host, "Thing", "n", Int)
  let judges : @plan.StepPlan = {
    ..step("judges", "Thing", At(OwnRow), []),
    arms: [
      {
        if_: Judged(Judge("judges", 0), n, n, called="judges"),
        then: Apply([Set(put("five", number(6L)))]),
      },
      { if_: Otherwise, then: Skip(Some("it is not")), },
    ],
  }
  let program = shelf(
    [],
    decides=true,
    items=[item("x", Int), item("key", words)],
    once=Some(PerCaller(["key"])),
    wires=[{ on: Born("Thing"), steps: [judges], after: [], }],
  )
  let log : @plan.EntityPlan = {
    name: "Log",
    columns: [column("text", words, Fixed), column("n", Int, Fixed)],
  }
  whole({
    ..program,
    entities: [..program.entities, log],
    limits: [..program.limits, limits("Log")],
    audits: ["Log"],
  })
}

///|
priv struct Raises {
  mut at : String
  mut with_ : Error
}

///|
fn Raises::here(self : Raises, at : String) -> Unit raise {
  if self.at == at {
    raise self.with_
  }
}

///|
fn everywhere_codes(raises : Raises) -> @code.Codes {
  let codes = hands_over([])
  guard codes.get(Decide("Go")) is Some(Decide(decide)) else { return codes }
  codes[Decide("Go")] = Decide(async fn(port, told) {
    raises.here("the decision of Go")
    decide(port, told)
  })
  codes[Judge("judges", 0)] = Judge((_, _) => {
    raises.here("judges")
    true
  })
  codes[Audit("Log")] = Audit(told => {
    raises.here("the record in Log")
    [Map([("text", Text(told.what)), ("n", Int(1L))])]
  })
  codes
}

///|
fn goes_on(x : Int64, key : String) -> @run.Cause {
  go_with([("x", Int(x)), ("key", Text(key))])
}

///|
let own_places : Array[String] = [
  "the decision of Go", "judges", "the record in Log",
]

///|
async test "an error of the application is told by its place, and nothing it says is" {
  let raises = { at: "", with_: Loud("pin 770077"), }
  let codes = everywhere_codes(raises)
  on_shelf(name="loud", everywhere_code, codes, async fn(bench) {
    let engine = bench.engine
    let had = everything(engine)
    for error in [(Loud("pin 770077") : Error), Failure("pin 770077")] {
      raises.with_ = error
      for at in own_places {
        raises.at = at
        assert_eq(
          answer_to(engine, goes_on(770077L, "k")),
          "broken: an error was raised by \{at}",
        )
        assert_eq(everything(engine), had)
      }
    }
    // After the commit: that it did not go is written down, and where.
    raises.at = "after"
    let later = opened_anew(bench, everywhere_code, codes, post_commit=[
      ("tells", async fn(_) { raises.here("after") }),
    ])
    let done = answer_to(later, goes_on(1L, "k"))
    assert_true(done.has_prefix("done "))
    let all = everything(engine)
    assert_true(all.contains("tells") && all.contains("post_commit"))
    says_none(done + all, ["770077"])
    raises.at = ""
  })
}

///|
async test "what the database says of a value goes no further" {
  let codes = everywhere_codes({ at: "", with_: Loud(""), })
  on_shelf(name="says", everywhere_code, codes, async fn(bench) {
    let engine = bench.engine
    let driver = engine.env.driver
    // The database has something against these that the application knows nothing of. What it says
    // has the value in it, and is seen to when it is asked without the engine.
    let ddl = match driver.dialect() {
      Sqlite =>
        [
          "CREATE UNIQUE INDEX \"odd\" ON \"Thing\" (\"n\")", "CREATE TRIGGER \"cast\" BEFORE INSERT ON \"Thing\" WHEN NEW.\"n\" = 770078 BEGIN SELECT RAISE(ABORT, 'pin 770078 is no number'); END",
          "CREATE TRIGGER \"room\" BEFORE INSERT ON \"Thing\" WHEN NEW.\"n\" = 770079 BEGIN SELECT RAISE(ABORT, 'pin 770079 has no room'); END",
        ]
      Postgres =>
        [
          "CREATE UNIQUE INDEX \"odd\" ON \"Thing\" (\"n\")", "CREATE INDEX \"cast\" ON \"Thing\" ((CASE WHEN \"n\" = 770078 THEN (\"n\"::text || 'x')::int ELSE 0 END))",
          "CREATE INDEX \"room\" ON \"Thing\" ((CASE WHEN \"n\" = 770079 THEN (\"n\"::text)::int2 ELSE 0::int2 END))",
        ]
    }
    for one in ddl {
      ignore(driver.execute(one, []))
    }
    assert_eq(end_of(engine, goes_on(770077L, "k")), "done")
    let had = everything(engine)
    for n in [770077L, 770078L, 770079L] {
      let how = answer_to(engine, goes_on(n, "k\{n}"))
      assert_true(how.has_prefix("broken: the database"))
      says_none(how, ["7700", "pin"])
      assert_eq(everything(engine), had)
    }
  })
}

///|
async test "a value that cannot be read back is told by its column" {
  let codes = everywhere_codes({ at: "", with_: Loud(""), })
  let program = {
    let reads = step("reads", "Thing", things(yes, with_new=true), [
      Set(put("n", plus(of_thing("n"), number(1L)))),
    ])
    let base = everywhere_code
    whole({
      ..base,
      asks: [{ ..base.asks[0], steps: [reads], decides: false, appends: [], }],
    })
  }
  on_shelf(name="unread", program, codes, async fn(bench) {
    let engine = bench.engine
    bench.seed([
      (
        "Thing",
        "t1",
        Map([
          ("box", Text("b1")),
          ("n", Int(1L)),
          ("by", Text("ann")),
          ("no", Int(1L)),
          ("state", Text("New")),
        ]),
      ),
    ])
    assert_eq(end_of(engine, goes_on(1L, "k")), "done")
    ignore(
      engine.env.driver.execute(
        "UPDATE \"Thing\" SET \"data\" = '\"pin 770077\"'",
        [],
      ),
    )
    let had = everything(engine)
    assert_true(had.contains("770077"))
    assert_eq(
      answer_to(engine, goes_on(1L, "k2")),
      "broken: not a value of the column Thing.data",
    )
    assert_eq(everything(engine), had)
  })
}

///|
/// A store for large objects that says too much when it fails.
priv struct LoudStore {
  under : Shelf
  mut fails : String
}

///|
fn LoudStore::does(self : LoudStore, what : String) -> Unit raise {
  if self.fails == what {
    raise Loud("\{what} of kiwi-9")
  }
}

///|
impl @run.BlobStore for LoudStore with fn put(self, key, body) {
  self.does("put")
  self.under.0[key] = body
}

///|
impl @run.BlobStore for LoudStore with fn get(self, key) {
  self.does("get")
  self.under.0.get(key)
}

///|
impl @run.BlobStore for LoudStore with fn delete(self, key) {
  self.does("delete")
  self.under.0.remove(key)
}

///|
async test "what a store for large objects says when it fails is told nobody" {
  on_shelf(
    name="store",
    everywhere_code,
    everywhere_codes({ at: "", with_: Loud(""), }),
    async fn(bench) {
      let store = { under: Shelf(Map([])), fails: "", }
      let engine = opened_anew(
        bench,
        everywhere_code,
        everywhere_codes({ at: "", with_: Loud(""), }),
        blobs=store,
      )
      let (env, tables) = (engine.env, engine.tables)
      let failed = "again: the store of large objects failed"
      let put = async fn() {
        @land.put_blob(env, tables, by=None, media="image/png", b"one")
      }
      guard put() is Many([Text(key), ..]) else { fail("it has a key") }
      store.fails = "put"
      assert_eq(ends(() => ignore(put())), failed)
      store.fails = "get"
      assert_eq(ends(() => ignore(@land.blob_body(env, tables, key))), failed)
      // Nobody has it, and it is to be taken away: it stays marked so until the store does it.
      store.fails = "delete"
      bench.clock.pass(2L * a_day)
      let round = async fn() {
        @land.blob_round(env, tables, @run.Halt::new()).did
      }
      assert_eq(round(), 0)
      says_none(everything(engine), ["kiwi-9"])
      store.fails = ""
      bench.clock.pass(a_day)
      assert_eq(round(), 2)
      assert_eq(store.under.0.length(), 0)
    },
  )
}

///|
async test "a setting that is secret and a digest key are not told by an error" {
  let program = {
    ..everywhere_code,
    settings: [{ name: "door", ty: hidden_pin, }],
    digest_keys: ["mine"],
  }
  let codes = everywhere_codes({ at: "", with_: Loud(""), })
  let mut held = ""
  let loud : @code.Code = Decide(async fn(port, _) {
    held = "\{@debug.to_string(port.setting("door"))} \{port.digest("mine", "x")}"
    raise Loud(held)
  })
  codes[Decide("Go")] = loud
  let bare = { ..program, settings: [], digest_keys: [], }
  on_shelf(name="setting", bare, codes, async fn(bench) {
    codes[Decide("Go")] = loud
    let engine = opened_anew(
      bench,
      program,
      codes,
      settings=Map([("door", Text("kiwi-9"))]),
    )
    let had = everything(engine)
    assert_eq(
      answer_to(engine, goes_on(1L, "k")),
      "broken: an error was raised by the decision of Go",
    )
    assert_true(held.contains("kiwi-9"))
    assert_eq(everything(engine), had)
    // One that was not declared, and a key there is not.
    codes[Decide("Go")] = Decide(async fn(port, _) {
      ignore(port.digest("the key mine", "kiwi-9"))
      []
    })
    let other = opened_anew(
      bench,
      program,
      codes,
      settings=Map([("door", Text("kiwi-9"))]),
    )
    assert_eq(
      answer_to(other, goes_on(1L, "k")),
      "broken: there is no digest key the key mine",
    )
    assert_eq(
      ends(() => {
        ignore(
          opened_anew(
            bench,
            everywhere_code,
            codes,
            settings=Map([("door", Text("kiwi-9"))]),
          ),
        )
      }),
      "broken: no such setting: door",
    )
  })
}

///|
/// What a record hands over for the one row it makes.
async fn recorded(cells : Array[(String, @plan.Value)]) -> String {
  let codes = everywhere_codes({ at: "", with_: Loud(""), })
  codes[Audit("Log")] = Audit(told => {
    if told.what == "Go" {
      [Map::from_array(cells)]
    } else {
      []
    }
  })
  let mut how = ""
  on_shelf(everywhere_code, codes, async fn(bench) {
    let had = everything(bench.engine)
    how = answer_to(bench.engine, goes_on(1L, "k"))
    if !how.has_prefix("done ") {
      assert_eq(everything(bench.engine), had)
    } else {
      assert_eq(bench.table("Log").length(), 1)
      how = "done"
    }
  })
  how
}

///|
async test "a record that does not make a whole row, and one no column takes, stops the dispatch" {
  let text = ("text", @plan.Value::Text("w"))
  let n = ("n", @plan.Value::Int(1L))
  assert_eq(recorded([text, n]), "done")
  assert_eq(recorded([text]), "broken: Log: Log.n is not given")
  assert_eq(
    recorded([text, n, ("more", Int(770077L))]),
    "broken: Log: Log has no column more",
  )
  assert_eq(
    recorded([text, ("n", Text("770077"))]),
    "broken: not a value of the column Log.n",
  )
  assert_eq(recorded([text, ("n", Null)]), "broken: Log: Log.n is empty")
}

///|
async test "an error of the database that the application raises is no refusal" {
  let raises = { at: "", with_: Loud(""), }
  let codes = everywhere_codes(raises)
  on_shelf(name="own", everywhere_code, codes, async fn(bench) {
    let engine = bench.engine
    let had = everything(engine)
    for
      error in [
        (@driver.DriverError::ConnectionFailed("pin 770077") : Error),
        @driver.DriverError::QueryFailed(
          message="pin 770077",
          sqlstate=Some("22P02"),
        ),
        @driver.DriverError::UniqueViolation(
          constraint=Some("pin 770077"),
          message="pin 770077",
        ),
      ] {
      raises.with_ = error
      for at in own_places {
        raises.at = at
        let how = answer_to(engine, goes_on(1L, "k"))
        assert_true(how.has_prefix("broken: "))
        says_none(how, ["770077"])
        assert_eq(everything(engine), had)
      }
    }
    raises.at = ""
  })
}
