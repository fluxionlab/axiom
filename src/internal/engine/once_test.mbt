// The same thing asked again by the same caller: what makes it the same, and what he is told.

///|
let memo : @plan.EntityPlan = {
  name: "Memo",
  columns: [
    column("a", words, Fixed),
    column("b", words, Fixed),
    column("by", Id("User"), Caller("User")),
  ],
  projects: None,
}

///|
let secret_words : @plan.TypePlan = Secret(words)

///|
/// Two interactions that take the same, and one by which he leaves.
fn memos(once : Array[String]) -> @plan.Program {
  let write : @plan.AskPlan = {
    ..pay_out,
    name: "Write",
    items: [
      item("a", words),
      item("b", words),
      item("secret", Opt(secret_words)),
      item("phone", Opt(Personal(Text(0, 20), false))),
      item("n", Opt(Int)),
      item("becomes", Edit(Opt(Int))),
      item(
        "files",
        List(
          Record({
            who: anybody,
            items: [
              item("file", NotPersonal(Blob, "a picture")),
              item("n", Opt(Int)),
            ],
            checks: [],
            unfit: [],
          }),
        ),
      ),
    ],
    checks: [],
    once: Some(PerCaller(once)),
    outcome: Done(ignoring=[]),
    appends: ["Memo"],
  }
  let leave : @plan.AskPlan = {
    ..write,
    name: "Leave",
    items: [item("a", words), item("b", words)],
    appends: [],
    decides: false,
    steps: [
      step(
        "leaves",
        "User",
        At(ById(MineId, missing=Some(Refuse(refusal("not_found", status=404))))),
        [Set(put("standing", Lit(Choice("Stopped"))))],
      ),
    ],
  }
  let once : Array[@plan.KeyLockPlan] = [
    { key: Once, why: Once, node: 0, when: Round(0), at: "the test", },
  ]
  let writes = (name : String) => @plan.RootPlan::{
    root: Asked(name),
    nodes: [
      node(name, Asked),
      node("Memo", Born, from={
        node: 0,
        rule: name,
        step: 0,
        branch: Decided,
        effect: 0,
      }),
    ],
    rows: [lock("User", Layer(0), Share, Caller)],
    keys: once,
  }
  whole({
    ..@plan.Program::empty(),
    entities: [user, memo],
    limits: [limits("User"), limits("Memo")],
    asks: [write, { ..write, name: "WriteToo", }, leave],
    digest_keys: ["mine"],
    fingerprint: "memos",
  })
}

///|
let memos_codes : @code.Codes = {
  let decide = @code.Code::Decide(async fn(_, told) {
    [
      Append(
        entity="Memo",
        id=None,
        Map::from_array([("a", told["a"]), ("b", told["b"])]),
      ),
    ]
  })
  Map::from_array([(Decide("Write"), decide), (Decide("WriteToo"), decide)])
}

///|
fn writing(
  a : String,
  b : String,
  more~ : Array[(String, @plan.Value)] = [],
  who~ : String = "ann",
  what~ : String = "Write",
) -> @run.Cause {
  let told = cells([("a", Text(a)), ("b", Text(b))])
  if what != "Leave" {
    told["files"] = Many([])
  }
  for one in more {
    told[one.0] = one.1
  }
  Asked(interaction=what, by=by_user(who), cells=told, seen=Map([]))
}

///|
/// "new", "again", or the word it is refused with.
async fn comes_as(engine : @engine.Engine, cause : @run.Cause) -> String {
  let had = events(engine)
  let mut again = false
  let how = ends(() => again = @engine.dispatch(engine, cause).replayed)
  let now = events(engine)
  assert_eq(now - had, if how == "done" && !again { 1 } else { 0 })
  if how != "done" {
    how
  } else if again {
    "again"
  } else {
    "new"
  }
}

///|
async test "who asks, what for and by which key tell whether it is the same" {
  on_each("once_keys", memos(["a", "b"]), memos_codes, async fn(engine, _) {
    let looks = async fn(cause : @run.Cause, how : String) {
      let came = comes_as(engine, cause)
      if came != how {
        let told = match cause {
          Asked(cells~, ..) => @debug.to_string(cells)
          _ => ""
        }
        fail("\{told}: \{came}, and not \{how}")
      }
    }
    looks(writing("x", "y"), "new")
    looks(writing("x", "y"), "again")
    looks(writing("x", "y", who="bob"), "new")
    looks(writing("x", "y", what="WriteToo"), "new")
    // Where one ends and the next begins; what looks like the end of a text; upper case.
    for
      pair in [
        ("a:b", "c"),
        ("a", "b:c"),
        ("a,b", "c"),
        ("a", "b,c"),
        ("a\"", "c"),
        ("a", "\"c"),
        ("a\\", "c"),
        ("a", "\\c"),
        ("ac", ""),
        ("", "ac"),
        ("X", "y"),
        ("x", "Y"),
        ("1:a", "1:c"),
        ("é", "e"),
        ("e\u{301}", "e"),
      ] {
      looks(writing(pair.0, pair.1), "new")
      looks(writing(pair.0, pair.1), "again")
    }
  })
  // Nothing at all is not the same as an empty text, nor as the word for nothing.
  on_each("once_none", memos(["a", "phone"]), memos_codes, async fn(engine, _) {
    for phone in [@plan.Value::Null, Text(""), Text("null"), Text("0")] {
      let ask = writing("x", "y", more=[("phone", phone)])
      assert_eq(comes_as(engine, ask), "new")
      assert_eq(comes_as(engine, ask), "again")
    }
    // Not to speak of what need not be given is to give nothing.
    assert_eq(comes_as(engine, writing("x", "y")), "again")
  })
}

///|
async test "the same key with something else is refused, wherever the difference is" {
  on_each("once_differs", memos(["a"]), memos_codes, async fn(engine, _) {
    let file = @land.put_blob(
      engine.env,
      engine.tables,
      by=Some({ kind: "User", id: "ann", }),
      media="image/png",
      b"one",
    )
    let one = (n : Array[(String, @plan.Value)]) => {
      @plan.Value::Many([One(cells([("file", file), ..n]))])
    }
    let first : Array[(String, @plan.Value)] = [
      ("secret", Text("one")),
      ("phone", Text("123")),
      ("n", Int(1L)),
      ("becomes", One(cells([("to", Int(1L))]))),
      ("files", one([("n", Int(1L))])),
    ]
    let with_ = (name : String, value : @plan.Value) => {
      first.map(x => if x.0 == name { (name, value) } else { x })
    }
    assert_eq(comes_as(engine, writing("k", "b", more=first)), "new")
    assert_eq(comes_as(engine, writing("k", "b", more=first)), "again")
    for
      other in [
        with_("secret", Text("two")),
        with_("phone", Text("124")),
        with_("n", Int(2L)),
        with_("n", Null),
        with_("becomes", One(cells([("to", Null)]))),
        with_("becomes", Null),
        with_("files", one([("n", Int(2L))])),
        with_("files", one([])),
        with_("files", Many([])),
      ] {
      assert_eq(
        comes_as(engine, writing("k", "b", more=other)),
        "replay_mismatch",
      )
    }
    assert_eq(
      comes_as(engine, writing("k", "c", more=first)),
      "replay_mismatch",
    )
    // To say that it becomes nothing is something else than not to speak of it.
    assert_eq(comes_as(engine, writing("e", "b")), "new")
    assert_eq(
      comes_as(engine, writing("e", "b", more=[("becomes", Null)])),
      "again",
    )
    // This is how the declaration tells that it stays as it is.
    assert_eq(
      comes_as(engine, writing("e", "b", more=[("becomes", One(cells([])))])),
      "again",
    )
    assert_eq(
      comes_as(
        engine,
        writing("e", "b", more=[("becomes", One(cells([("to", Null)])))]),
      ),
      "replay_mismatch",
    )
    // Deep inside too, what need not be given and is not is nothing.
    assert_eq(
      comes_as(engine, writing("f", "b", more=[("files", one([]))])),
      "new",
    )
    assert_eq(
      comes_as(engine, writing("f", "b", more=[("files", one([("n", Null)]))])),
      "again",
    )
  })
}

///|
async test "who is not let in any more is told that it was done, and nothing else" {
  on_each("once_left", memos(["a"]), memos_codes, async fn(engine, _) {
    assert_eq(comes_as(engine, writing("k", "b")), "new")
    let leave = writing("k", "b", what="Leave")
    assert_eq(comes_as(engine, leave), "new")
    for ask in [leave, writing("k", "b")] {
      assert_eq(comes_as(engine, ask), "already_done")
    }
    assert_eq(comes_as(engine, writing("k", "c")), "replay_mismatch")
    assert_eq(comes_as(engine, writing("l", "b")), "stopped")
    // Nor is he told that somebody else has done it.
    assert_eq(comes_as(engine, writing("bobs", "b", who="bob")), "new")
    assert_eq(comes_as(engine, writing("bobs", "b")), "stopped")
  })
}

///|
async test "what is personal or secret cannot be found out from the digests" {
  on_each("once_digests", memos(["a", "phone"]), memos_codes, async fn(
    engine,
    _,
  ) {
    let last = async fn() {
      let found = engine.env.driver.query(
        "SELECT * FROM \{@names.kernel_table(Event)} WHERE once_key IS NOT NULL ORDER BY done_at",
        [],
      )
      guard found is [one] else { fail("there is one event") }
      one
    }
    let told = cells([
      ("a", Text("k")),
      ("b", Text("b")),
      ("secret", Text("731964")),
      ("phone", Text("5550199")),
      ("n", Null),
      ("becomes", Null),
      ("files", Many([])),
    ])
    let ask = @run.Cause::Asked(
      interaction="Write",
      by=by_user("ann"),
      cells=told,
      seen=Map([]),
    )
    assert_eq(comes_as(engine, ask), "new")
    let event = last()
    let as_text = @debug.to_string(event)
    for word in ["731964", "5550199"] {
      assert_eq(as_text.contains(word), false)
    }
    let plain = (values : Array[@plan.Value]) => {
      @digest.sha256_hex(@names.spelled(Many([Text("Write"), ..values])))
    }
    let digests = [event.get("once_key"), event.get("payload_digest")]
    let guessed = [
      plain([Text("user"), Text("ann"), Text("k"), Text("5550199")]),
      plain([One(told)]),
    ]
    for i, one in digests {
      assert_eq(one is Some(Text(_)), true)
      assert_eq(one == Some(Text(guessed[i])), false)
    }
  })
  // This is how they would be found out where nothing is hidden, so the test above looks for the
  // right thing.
  let open = {
    let program = memos(["a"])
    let asks = program.asks.map(a => {
      ..a,
      items: a.items.filter(i => i.name is ("a" | "b")),
    })
    { ..program, asks, }
  }
  on_each("once_plain", open, memos_codes, async fn(engine, _) {
    let told = cells([("a", Text("k")), ("b", Text("b"))])
    ignore(
      @engine.dispatch(
        engine,
        Asked(interaction="Write", by=by_user("ann"), cells=told, seen=Map([])),
      ),
    )
    let plain = (values : Array[@plan.Value]) => {
      @digest.sha256_hex(@names.spelled(Many([Text("Write"), ..values])))
    }
    let found = engine.env.driver.query(
      "SELECT once_key, payload_digest FROM \{@names.kernel_table(Event)} WHERE once_key IS NOT NULL",
      [],
    )
    guard found is [event] else { fail("there is one event") }
    assert_eq(
      event.get("once_key"),
      Some(Text(plain([Text("user"), Text("ann"), Text("k")]))),
    )
    assert_eq(event.get("payload_digest"), Some(Text(plain([One(told)]))))
  })
}

///|
async test "a large object in a payload has to be his" {
  on_each("once_blobs", memos(["a"]), memos_codes, async fn(engine, _) {
    let put = async fn(by : @land.Owner?, body : Bytes) {
      @land.put_blob(engine.env, engine.tables, by~, media="image/png", body)
    }
    let hers = put(Some({ kind: "User", id: "ann", }), b"hers")
    let theirs = put(Some({ kind: "User", id: "bob", }), b"theirs")
    let nobodys = put(None, b"nobodys")
    let nowhere = @plan.Value::Many([
      Text("no such key"),
      Int(4L),
      Text("image/png"),
    ])
    let with_ = (files : Array[@plan.Value]) => {
      [
        (
          "files",
          @plan.Value::Many(
            files.map(f => @plan.Value::One(cells([("file", f)]))),
          ),
        ),
      ]
    }
    let mut n = 0
    let says = async fn(files : Array[@plan.Value], who : String) {
      n += 1
      let mut how = "done"
      try
        @engine.dispatch(engine, writing("k\{n}", "b", more=with_(files), who~))
      catch {
        @run.Stop::Refused(plan, at~, about~) =>
          how = "\{plan.code} \{at} \{@debug.to_string(about)}"
        error => raise error
      } noraise {
        _ => ()
      }
      how
    }
    assert_eq(says([hers], "ann"), "done")
    assert_eq(says([hers, hers], "ann"), "done")
    assert_eq(says([theirs], "bob"), "done")
    let answers = [
      says([theirs], "ann"),
      says([hers, theirs], "ann"),
      says([nobodys], "ann"),
      says([nowhere], "ann"),
    ]
    assert_eq(answers[0].has_prefix("bad_value Write "), true)
    for one in answers {
      assert_eq(one, answers[0])
    }
    assert_eq(count(engine, "Memo"), 3)
  })
}

///|
async test "JSON written in another way is the same wherever in the payload it lies" {
  let noted = record([item("d", Json), item("e", Opt(Json))])
  let places : Array[(@plan.TypePlan, (String) -> @plan.Value)] = [
    (Json, s => Text(s)),
    (List(Json), s => Many([Text("[]"), Text(s)])),
    (Edit(Json), s => One({ "to": Text(s) })),
    (noted, s => One({ "d": Text("[]"), "e": Text(s) })),
    (List(noted), s => Many([One({ "d": Text(s), "e": Null })])),
  ]
  let pairs = [
    ("{\"a\":1}", "{ \"a\" : 10e-1 }", true),
    ("{\"a\":{\"x\":1,\"y\":[2]}}", "{\"a\":{\"y\":[2.0],\"x\":1}}", true),
    ("\"A\"", "\"\\u0041\"", true),
    ("9007199254740993", "9007199254740992", false),
    ("[1,2]", "[2,1]", false),
  ]
  for n, place in places {
    let (ty, of) = place
    // As something that is asked with the key, and as a part of the key.
    for in_key in [false, true] {
      let program = shelf(
        [],
        items=[item("x", Int), item("key", words), item("data", ty)],
        once=Some(PerCaller(if in_key { ["key", "data"] } else { ["key"] })),
      )
      let ask = (key : String, data : String) => {
        go_with([("x", Int(1L)), ("key", Text(key)), ("data", of(data))])
      }
      plainly(() => {
        on_shelf(name="json_\{n}_\{in_key}", program, Map([]), async fn(bench) {
          for i, pair in pairs {
            let (one, other, same) = pair
            assert_eq(end_of(bench.engine, ask("k\{i}", one)), "done")
            assert_eq(
              end_of(bench.engine, ask("k\{i}", other)),
              if same {
                "replayed"
              } else if in_key {
                "done"
              } else {
                "replay_mismatch"
              },
              msg="\{@debug.to_string(ty)}, in the key \{in_key}: \{one} and \{other}",
            )
          }
        })
      })
    }
  }
}
