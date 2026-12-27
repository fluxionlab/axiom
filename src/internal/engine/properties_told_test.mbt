// Who is told what. A secret and what is personal is where it belongs and nowhere else, and an error
// says what went wrong without the value it went wrong with.

///|
let hidden_pin : @plan.TypePlan = Secret(Text(1, 40))

///|
fn record(items : Array[@plan.ItemPlan]) -> @plan.TypePlan {
  Record({ who: anybody, items, checks: [], unfit: [], })
}

///|
/// A secret three records down, with a word beside it on every level.
let three_deep : @plan.TypePlan = record([
  item("word", words),
  item(
    "in",
    record([
      item("word", words),
      item("in", record([item("word", words), item("pin", hidden_pin)])),
    ]),
  ),
])

///|
let gone_404 : @plan.RefusalPlan = refusal("not_found", status=404)

///|
/// The safe an interaction names.
fn its_safe(name : String) -> @plan.HostPlan {
  At(
    ById(cell(Event, name, "safe", Id("Safe")), missing=Some(Refuse(gone_404))),
  )
}

///|
let safe_of_copy : @plan.Ast = cell(Host, "Copy", "pin", hidden_pin, hops=[
  hop("safe", "Safe"),
])

///|
/// Only who has the safe sees what is in it.
let who_has_it : @plan.PolicyPlan = {
  name: "who_has_it",
  entity: "Safe",
  who: anybody,
  where_: same(cell(Line, "Safe", "owner", Id("User")), MineId),
  shows: ["word", "pin", "state"].map(c => {
    path: { from: "Safe", hops: [], column: c, ty: words, },
    even_if_hidden: None,
  }),
  only_by: [],
  only_to_exclude: false,
}

///|
/// `Keep` puts a safe there with all kinds of secrets in what it is given, `Take` makes a copy that
/// is sent away and falls due, `Try` asks whether a secret is the one of the safe, `Hush` empties what
/// was said of it.
let safes : @plan.Program = {
  let safe : @plan.EntityPlan = {
    name: "Safe",
    columns: [
      column("owner", Id("User"), Link),
      column("word", words, Mutable),
      column("pin", hidden_pin, Mutable, owners=of_the_owner("Safe", [])),
      {
        ..column("lock_pin", hidden_pin, Mutable),
        group: Some(("lock", "Lock")),
      },
      column("data", Opt(Json), Mutable),
      column(
        "said",
        Opt(private_words),
        Mutable,
        owners=of_the_owner("Safe", []),
      ),
      column("print", Opt(words), Kept(Ok(Null))),
      state("state", ["Shut", "Open"], ["Shut"], [("Shut", ["Open"])]),
    ],
    projects: None,
  }
  let copy : @plan.EntityPlan = {
    name: "Copy",
    columns: [
      column("safe", Id("Safe"), Link),
      column("pin", Opt(hidden_pin), Kept(Ok(Null))),
      column("at", Time, Mutable),
      state("state", ["Asking", "Sent", "Refused", "Unclear"], ["Asking"], [
        ("Asking", ["Sent", "Refused", "Unclear"]),
        ("Unclear", ["Sent", "Refused"]),
      ]),
    ],
    projects: None,
  }
  let ask = (name, items, steps) => @plan.AskPlan::{
    ..pay_out,
    name,
    items,
    checks: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: [],
    decides: false,
    steps,
  }
  let a_safe = item("safe", Id("Safe"))
  let print = (of : @plan.Ast) => @plan.Ast::Apply(Digest("mine"), [of])
  let tried = print(cell(Event, "Try", "pin", Opt(hidden_pin)))
  let of_print = cell(Host, "Safe", "print", Opt(words))
  let copies : (@plan.EffectPlan) -> @plan.StepPlan = first => {
    step("copies", "Copy", At(OwnRow), [first, Set(put("pin", safe_of_copy))])
  }
  whole({
    ..@plan.Program::empty(),
    entities: [left_behind, safe, copy],
    limits: [
      limits("User"),
      limits("Safe", keys=[
        {
          columns: ["word"],
          while_: None,
          or_refuse: refusal("taken"),
          replays: true,
          gives_back: ["pin"],
          pair: false,
          itself: None,
        },
      ]),
      limits("Copy"),
    ],
    asks: [
      {
        ..ask(
          "Keep",
          [
            item("whom", Id("User")),
            item("word", words),
            item("pin", hidden_pin),
            item("lock_pin", hidden_pin),
            item("data", Opt(Json)),
            {
              ..item("said", Opt(private_words)),
              owners: [
                {
                  path: {
                    from: "Keep",
                    hops: [],
                    column: "whom",
                    ty: Id("User"),
                  },
                  to: "User",
                  shared: false,
                  once: true,
                },
              ],
            },
            item("deep", three_deep),
            item(
              "list",
              List(record([item("word", words), item("pin", hidden_pin)])),
            ),
            item("becomes", Edit(hidden_pin)),
            item("way", Secret(OneOf(["left", "right"]))),
          ],
          [],
        ),
        appends: ["Safe"],
        decides: true,
        outcome: StateOrNumber(entity="Safe", column="state"),
      },
      ask("Take", [a_safe, item("at", Time)], [
        step("takes", "Safe", its_safe("Take"), [
          Born(entity="Copy", [
            put("safe", IdOf(Host)),
            put("at", cell(Event, "Take", "at", Time)),
            put("state", Lit(Choice("Asking"))),
          ]),
        ]),
      ]),
      ask("Try", [a_safe, item("pin", Opt(hidden_pin))], [
        {
          ..step("tries", "Safe", its_safe("Try"), []),
          arms: [
            {
              if_: When(
                Apply(Known(false), [
                  tried,
                  Apply(Known(false), [
                    of_print,
                    same(Apply(There, [of_print]), Apply(There, [tried])),
                  ]),
                ]),
              ),
              then: Apply([
                Moves(
                  column="state",
                  from=["Shut"],
                  to="Open",
                  or_refuse=Some(refusal("open_already")),
                ),
              ]),
            },
            { if_: Otherwise, then: Refuse(refusal("wrong_pin")), },
          ],
        },
      ]),
      ask("Print", [a_safe, item("pin", Opt(hidden_pin))], [
        step("prints_anew", "Safe", its_safe("Print"), [
          Set(put("print", print(cell(Event, "Print", "pin", Opt(hidden_pin))))),
        ]),
      ]),
      ask("Hush", [a_safe], [
        step("hushes", "Safe", its_safe("Hush"), [
          Set(put("said", Lit(NoValue))),
        ]),
      ]),
      ask("Clear", [a_safe], [
        step("clears", "Safe", its_safe("Clear"), [Remove]),
      ]),
    ],
    wires: [
      {
        on: Born("Safe"),
        steps: [
          step("prints", "Safe", At(OwnRow), [
            Set(put("print", print(cell(Event, "Safe", "pin", hidden_pin)))),
          ]),
        ],
        after: [],
      },
    ],
    processes: [
      {
        ..send_payout,
        name: "Send",
        entity: "Copy",
        sends: [],
        receipt: [
          item("reference", words),
          item("code", hidden_pin),
          item(
            "all",
            List(record([item("word", words), item("pin", hidden_pin)])),
          ),
        ],
        completed: [
          copies(
            Moves(
              column="state",
              from=["Asking", "Unclear"],
              to="Sent",
              or_refuse=Some(refusal("not_waiting")),
            ),
          ),
        ],
        failed: [
          step("fails", "Copy", At(OwnRow), [
            Moves(
              column="state",
              from=["Asking", "Unclear"],
              to="Refused",
              or_refuse=Some(refusal("not_waiting")),
            ),
          ]),
        ],
      },
    ],
    timers: [
      {
        name: "Falls",
        entity: "Copy",
        at: "at",
        while_: same(
          cell(
            Host,
            "Copy",
            "state",
            OneOf(["Asking", "Sent", "Refused", "Unclear"]),
          ),
          Lit(Choice("Asking")),
        ),
        steps: [
          {
            ..copies(
              Moves(
                column="state",
                from=["Asking"],
                to="Unclear",
                or_refuse=None,
              ),
            ),
            name: "falls",
          },
        ],
      },
    ],
    queries: [
      {
        ..all_payouts,
        name: "his_safes",
        entity: "Safe",
        under: [who_has_it],
        on_record: false,
      },
    ],
    policies: [who_has_it],
    digest_keys: ["mine"],
    fingerprint: "safes",
  })
}

///|
/// What the application was handed on every way.
priv struct Heard {
  decided : Array[@plan.Cells]
  /// After the commit: by what, by whom, and what the record has of it.
  after : Array[(String, String, Array[@code.ToldChange])]
}

///|
fn safes_codes(heard : Heard) -> @code.Codes {
  Map::from_array([
    (
      Decide("Keep"),
      @code.Code::Decide(async fn(_, told) {
        heard.decided.push(told)
        [
          Append(
            entity="Safe",
            id=None,
            Map::from_array([
              ("owner", told["whom"]),
              ("word", told["word"]),
              ("pin", told["pin"]),
              ("lock_pin", told["lock_pin"]),
              ("data", told["data"]),
              ("said", told["said"]),
              ("state", Text("Shut")),
            ]),
          ),
        ]
      }),
    ),
  ])
}

///|
/// The same tables, with what a bench does not take: keys for the digests, settings, a store for
/// large objects, somebody told after the commit, a database that fails.
async fn opened_anew(
  bench : @trial.Bench,
  program : @plan.Program,
  codes : @code.Codes,
  post_commit~ : Array[(String, async (@code.Told) -> Unit)] = [],
  settings~ : Map[String, @plan.Value] = Map([]),
  blobs~ : &@run.BlobStore = Shelf(Map([])),
  driver~ : &@driver.DatabaseDriver = bench.engine.env.driver,
) -> @engine.Engine {
  let env = @run.Env::new(
    bench.engine.env.cap,
    driver,
    program,
    clock=bench.clock.clock(),
    blobs=Some(blobs),
    settings~,
    digest_keys=Map::from_iter(
      program.digest_keys.iter().map(k => (k, b"the key \{k}")),
    ),
    in_test=true,
  )
  @engine.Engine::open(
    env,
    codes,
    post_commit~,
    take_back=false,
    table=@meet.judged(program).table,
  )
}

///|
async fn on_safes(
  name : String,
  f : async (@trial.Bench, @engine.Engine, Heard) -> Unit,
) -> Unit {
  let heard = { decided: [], after: [], }
  let codes = safes_codes(heard)
  let bare = { ..safes, digest_keys: [], }
  @trial.on_both("told_\{name}", bare, codes, async fn(bench) {
    plainly(async fn() {
      bench.seed([in_the_attic[0], in_the_attic[1]])
      let engine = opened_anew(bench, safes, codes, post_commit=[
        (
          "hears",
          async fn(told) {
            heard.after.push((told.what, told.who, (told.changes)()))
          },
        ),
      ])
      heard.decided.clear()
      heard.after.clear()
      f(bench, engine, heard)
    })
  })
}

///|
/// All of the database but these tables, where it is meant to be.
async fn besides(engine : @engine.Engine, but : Array[String]) -> String {
  let driver = engine.env.driver
  let names = driver.query(
    match driver.dialect() {
      Sqlite =>
        "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"
      Postgres =>
        "SELECT c.relname::text FROM pg_class c WHERE c.relkind = 'r' AND c.relnamespace = current_schema()::regnamespace ORDER BY c.relname"
    },
    [],
  )
  let out = StringBuilder()
  for name in names {
    guard name.get_at(0) is Some(Text(name)) else { continue }
    if but.iter().any(e => @names.table(e) == "\"\{name}\"") {
      continue
    }
    for row in driver.query("SELECT * FROM \"\{name}\"", []) {
      out.write_string("\{name}: \{@debug.to_string(row.values)}\n")
    }
  }
  out.to_string()
}

///|
/// What one of the tables has in it.
async fn within(engine : @engine.Engine, entity : String) -> String {
  @debug.to_string(rows(engine, entity).map(r => r.cells))
}

///|
fn says_none(text : String, of : Array[String]) -> Unit raise {
  for word in of {
    if text.contains(word) {
      fail("\{word} is told where it has no place")
    }
  }
}

///|
fn keeping(
  pin : String,
  more~ : Array[(String, @plan.Value)] = [],
  who~ : String = "ann",
) -> @run.Cause {
  let inner = (cells : Array[(String, @plan.Value)]) => {
    @plan.Value::One(Map::from_array(cells))
  }
  asks_for(
    "Keep",
    who~,
    [
      ("whom", Text("ann")),
      ("word", Text("beside-0")),
      ("pin", Text(pin)),
      ("lock_pin", Text("mango-7")),
      ("data", Null),
      ("said", Null),
      (
        "deep",
        inner([
          ("word", Text("beside-1")),
          (
            "in",
            inner([
              ("word", Text("beside-2")),
              (
                "in",
                inner([("word", Text("beside-3")), ("pin", Text("lychee-3"))]),
              ),
            ]),
          ),
        ]),
      ),
      (
        "list",
        Many([inner([("word", Text("beside-4")), ("pin", Text("papaya-5"))])]),
      ),
      ("becomes", inner([("to", Text("quince-6"))])),
      ("way", Text("left")),
      ..more,
    ],
  )
}

///|
let all_secrets : Array[String] = [
  "kiwi-9", "mango-7", "lychee-3", "papaya-5", "quince-6",
]

///|
async test "a secret is in its column and nowhere else, however deep in the payload it was" {
  on_safes("deep", async fn(bench, engine, heard) {
    let done = @engine.dispatch(engine, keeping("kiwi-9"))
    // All of them came to where they were to come.
    let decided = @debug.to_string(heard.decided[0])
    for word in all_secrets {
      assert_true(decided.contains(word))
    }
    let kept = within(engine, "Safe")
    assert_true(kept.contains("kiwi-9") && kept.contains("mango-7"))
    assert_eq(heard.after.length(), 1)
    says_none(besides(engine, ["Safe"]), all_secrets)
    says_none(@debug.to_string((heard.after, done)), all_secrets)
    // What stood beside them is kept.
    let event = payload_of(engine, "Keep")
    for word in ["beside-0", "beside-1", "beside-2", "beside-3", "beside-4"] {
      assert_true(event.contains(word))
    }
    // When the row goes they are told to have gone, and nothing else.
    let told = record_of(
      engine,
      @engine.dispatch(
        engine,
        asks_for("Clear", [("safe", Text(the_safe(engine)))]),
      ),
    )
    guard told is [{ what: Removed, cells, .. }] else { fail("one row goes") }
    for name in ["pin", "lock_pin", "said"] {
      guard cells.iter().find_first(c => c.column == name)
        is Some({ hidden: true, was: Null, now: Null, .. }) else {
        fail(name)
      }
    }
    guard cells.iter().find_first(c => c.column == "word")
      is Some({ hidden: false, was: Text("beside-0"), now: Null, .. }) else {
      fail("the word")
    }
    says_none(everything(engine), all_secrets)
    ignore(bench)
  })
}

///|
/// The payload as it is kept with the one event of this name.
async fn payload_of(engine : @engine.Engine, name : String) -> String {
  guard engine.env.driver.query(
      "SELECT \"payload\" FROM \{@names.kernel_table(Event)} WHERE \"name\" = '\{name}'",
      [],
    )
    is [row] &&
    row.get_at(0) is Some(Text(text)) else {
    fail("there is one event \{name}")
  }
  text
}

///|
async test "a secret that reads like what stands beside it takes nothing of that with it" {
  on_safes("alike", async fn(_, engine, heard) {
    let data = "{\"pin\":\"2026\",\"lock_pin\":2026}"
    ignore(
      @engine.dispatch(
        engine,
        keeping("2026", more=[("word", Text("2026")), ("data", Text(data))]),
      ),
    )
    let cells = rows(engine, "Safe")[0].cells
    assert_eq(["word", "pin", "data"].map(c => cells.get(c)), [
      Some(Text("2026")),
      Some(Text("2026")),
      Some(Text(data)),
    ])
    let done = @engine.dispatch(
      engine,
      asks_for("Clear", [("safe", Text(the_safe(engine)))]),
    )
    let gone = record_of(engine, done)[0].cells
    assert_eq(
      ["word", "pin", "data"].map(c => {
        gone.iter().find_first(g => g.column == c).map(g => g.was)
      }),
      [Some(Text("2026")), Some(Null), Some(Text(data))],
    )
    // Once as the word, twice in the data, and not as the secret.
    let payload = payload_of(engine, "Keep")
    assert_eq(payload.split("2026").count(), 4)
  })
}

///|
/// Everything that is said to whoever asked.
async fn answer_to(engine : @engine.Engine, cause : @run.Cause) -> String {
  let mut said = ""
  try @engine.dispatch(engine, cause) catch {
    @run.Stop::Refused(plan, at~, about~) =>
      said = @debug.to_string((plan.code, at, about))
    @run.Stop::Broken(why) => said = "broken: \{why}"
    @run.Stop::Again(why) => said = "again: \{why}"
    error => raise error
  } noraise {
    done => said = "done \{@debug.to_string(done)}"
  }
  said
}

///|
async test "a value that will not do is refused by its name, and not told again" {
  on_safes("refused", async fn(_, engine, _) {
    let one = (cells : Array[(String, @plan.Value)]) => {
      @plan.Value::One(Map::from_array(cells))
    }
    let long = "kiwi-9 " + "x".repeat(40)
    let had = everything(engine)
    let says = async fn(
      name : String,
      value : @plan.Value,
      at : String,
      field : String,
      rule : String,
      limit : Int32?,
    ) {
      let mut said = false
      try @engine.dispatch(engine, keeping("a", more=[(name, value)])) catch {
        @run.Stop::Refused(plan, at=there, about~) => {
          assert_eq(plan.code, "bad_value")
          assert_eq(there, at)
          assert_eq(about, Some({ field, rule, limit, }))
          said = true
        }
        error => raise error
      } noraise {
        _ => ()
      }
      assert_true(said)
    }
    says("pin", Text(long), "Keep", "pin", "at_most", Some(40))
    says("way", Text("kiwi-9"), "Keep", "way", "one_of", None)
    says(
      "said",
      Text("Zebedee" + "x".repeat(100)),
      "Keep",
      "said",
      "at_most",
      Some(100),
    )
    says(
      "becomes",
      one([("to", Text(long))]),
      "Keep",
      "becomes",
      "at_most",
      Some(40),
    )
    says(
      "list",
      Many([one([("word", Text("w")), ("pin", Text(long))])]),
      "Keep.list",
      "pin",
      "at_most",
      Some(40),
    )
    // Not of its type at all: that is whoever calls the engine.
    let how = answer_to(
      engine,
      keeping("a", more=[("pin", Many([Text("kiwi-9")]))]),
    )
    assert_eq(how, "broken: Keep.pin is not of its type")
    assert_eq(everything(engine), had)
  })
}

///|
/// The id of the one safe there is.
async fn the_safe(engine : @engine.Engine) -> String {
  guard rows(engine, "Safe") is [safe] else { fail("there is one safe") }
  safe.key.id
}

///|
async test "nor is it told by what an answer or a date that has come brings about" {
  on_safes("others", async fn(bench, engine, heard) {
    ignore(@engine.dispatch(engine, keeping("kiwi-9")))
    let safe = the_safe(engine)
    let now = bench.clock.clock()()
    let take = async fn() -> @plan.RowKey {
      let done = @engine.dispatch(
        engine,
        asks_for("Take", [("safe", Text(safe)), ("at", Int(now))]),
      )
      guard done.born.iter().find_first(r => r.entity == "Copy") is Some(copy) else {
        fail("there is a copy")
      }
      copy
    }
    let pin_of = async fn(key : @plan.RowKey) -> (@plan.Value?, @plan.Value?) {
      guard rows(engine, "Copy").iter().find_first(r => r.key == key)
        is Some(row) else {
        fail("it is there")
      }
      (row.cells.get("state"), row.cells.get("pin"))
    }
    let answered = take()
    let answer = cells([
      ("reference", Text("beside-5")),
      ("code", Text("damson-8")),
      (
        "all",
        Many([
          One(
            Map::from_array([
              ("word", Text("beside-6")),
              ("pin", Text("medlar-2")),
            ]),
          ),
        ]),
      ),
    ])
    let sent = @engine.dispatch(
      engine,
      Answered(
        received=None,
        process="Send",
        host=answered,
        against=None,
        Completed(answer),
      ),
    )
    assert_true(sent.event is Some(_))
    assert_eq(pin_of(answered), (Some(Text("Sent")), Some(Text("kiwi-9"))))
    let fallen = take()
    let due = @engine.dispatch(engine, Due(timer="Falls", host=fallen, at=now))
    assert_true(due.event is Some(_))
    assert_eq(pin_of(fallen), (Some(Text("Unclear")), Some(Text("kiwi-9"))))
    let none = [..all_secrets, "damson-8", "medlar-2"]
    says_none(besides(engine, ["Safe", "Copy"]), none)
    assert_eq(heard.after.length(), 5)
    says_none(@debug.to_string((heard.after, sent, due)), none)
    let payload = payload_of(engine, "Send")
    assert_true(payload.contains("beside-5") && payload.contains("beside-6"))
  })
}

///|
async test "a secret the key hands back is told to him who may see it, and is written down nowhere" {
  on_safes("back", async fn(_, engine, heard) {
    let first = @engine.dispatch(engine, keeping("kiwi-9"))
    assert_eq(first.given, Map([]))
    let safe : @plan.RowKey = { entity: "Safe", id: the_safe(engine), }
    let again = @engine.dispatch(engine, keeping("kiwi-9"))
    assert_eq(again.result, Some((safe, Some("Shut"))))
    assert_eq(again.given, Map([("pin", Text("kiwi-9"))]))
    // Somebody else says the same, and is told the number of it.
    let other = @engine.dispatch(engine, keeping("kiwi-9", who="bob"))
    assert_eq((other.result, other.given), (Some((safe, None)), Map([])))
    says_none(@debug.to_string(other), all_secrets)
    assert_eq(rows(engine, "Safe").length(), 1)
    says_none(besides(engine, ["Safe"]), all_secrets)
    says_none(@debug.to_string(heard.after), all_secrets)
    // With another secret it is not the same, and not told that either.
    let wrong = answer_to(engine, keeping("plum-1", who="bob"))
    assert_true(wrong.contains("taken"))
    says_none(wrong, ["kiwi-9", "plum-1"])
  })
}

///|
async test "a secret is asked for by its digest, and of none there is none" {
  on_safes("digest", async fn(_, engine, heard) {
    ignore(@engine.dispatch(engine, keeping("kiwi-9")))
    let safe = ("safe", @plan.Value::Text(the_safe(engine)))
    let print = async fn() { rows(engine, "Safe")[0].cells.get("print") }
    let digest : @plan.Value = Text(engine.env.digest("mine", "kiwi-9"))
    assert_eq(print(), Some(digest))
    let tries = (pin : @plan.Value) => asks_for("Try", [safe, ("pin", pin)])
    let wrong = answer_to(engine, tries(Text("damson-8")))
    assert_eq(end_of(engine, tries(Text("damson-8"))), "wrong_pin")
    says_none(wrong, ["damson-8", "kiwi-9"])
    assert_eq(end_of(engine, tries(Null)), "wrong_pin")
    assert_eq(end_of(engine, tries(Text("kiwi-9"))), "done")
    assert_eq(rows(engine, "Safe")[0].cells.get("state"), Some(Text("Open")))
    let prints = (pin : @plan.Value) => asks_for("Print", [safe, ("pin", pin)])
    assert_eq(end_of(engine, prints(Null)), "done")
    assert_eq(print(), Some(Null))
    assert_eq(end_of(engine, prints(Text("kiwi-9"))), "done")
    assert_eq(print(), Some(digest))
    says_none(besides(engine, ["Safe"]), ["damson-8", ..all_secrets])
    says_none(@debug.to_string(heard.after), all_secrets)
  })
}

///|
async test "what a rule has emptied of somebody's is not told by the record of it" {
  on_safes("hushed", async fn(bench, engine, heard) {
    bench.seed([
      (
        "Safe",
        "s1",
        Map([
          ("owner", Text("ann")),
          ("word", Text("w")),
          ("pin", Text("kiwi-9")),
          ("lock_pin", Text("mango-7")),
          ("data", Null),
          ("said", Text("Vermilion")),
          ("state", Text("Shut")),
        ]),
      ),
    ])
    assert_true(within(engine, "Safe").contains("Vermilion"))
    says_none(besides(engine, ["Safe"]), ["Vermilion"])
    assert_eq(end_of(engine, asks_for("Hush", [("safe", Text("s1"))])), "done")
    assert_eq(rows(engine, "Safe")[0].cells.get("said"), Some(Null))
    says_none(everything(engine), ["Vermilion"])
    guard heard.after is [(_, _, [{ cells: [cell], what: Changed, .. }])] else {
      fail("one cell")
    }
    assert_eq(
      (cell.column, cell.hidden, cell.was, cell.now),
      ("said", true, Null, Null),
    )
  })
}
