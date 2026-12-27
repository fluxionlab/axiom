// What is taken out of personal data and sent as a plain value: it is read when it is sent, as personal
// data is, and what stands in for somebody who was erased never takes the place of what was sent before.

///|
let his_name : @plan.TypePlan = Personal(Text(1, 100), false)

///|
fn or_nobody(value : @plan.Ast) -> @plan.Ast {
  Apply(OrErased, [value, Lit(Of(words, Text("nobody")))])
}

///|
let of_owner : @plan.Ast = cell(Host, "Payout", "name", his_name, hops=[
  { via: "owner", to: "User", maybe: false, now: false, },
])

///|
/// Payouts of whoever has this name.
fn if_named(name : String) -> @plan.WhoPlan {
  {
    ..anybody,
    name: "payout",
    of: Some(payout),
    live: [
      {
        cond: Apply(Equal, [
          or_nobody(
            Mine({
              from: "Payout",
              hops: [{ via: "owner", to: "User", maybe: false, now: false, }],
              column: "name",
              ty: his_name,
            }),
          ),
          Lit(Of(words, Text(name))),
        ]),
        or_refuse: refusal("not_counted", status=403),
      },
    ],
  }
}

///|
/// All that can be sent of it: the name itself, as the row has it that refers to him; what a rule wrote
/// into a column with it; what is computed from what was said of the payout; and the name as what it is.
fn sends_of(name : String) -> @plan.SentPlan {
  let host = (column : String, ty : @plan.TypePlan) => {
    cell(Host, "Payout", column, ty)
  }
  match name {
    "taken" => { name, ty: words, value: or_nobody(of_owner), anew: None, }
    "memo" =>
      { name, ty: Opt(words), value: host("memo", Opt(words)), anew: None, }
    "said" =>
      { name, ty: Opt(words), value: host("said", Opt(words)), anew: None, }
    "looked" =>
      { name, ty: words, value: or_nobody(host("his", his_name)), anew: None, }
    // The end of the name, as the row has it that keeps the name.
    "tail" =>
      {
        name,
        ty: words,
        value: or_nobody(
          cell(Host, "Payout", "ending", his_name, hops=[
            { via: "owner", to: "User", maybe: false, now: false, },
          ]),
        ),
        anew: None,
      }
    // By way of a reference that stands in no row: it is looked up.
    "by_way" =>
      {
        name,
        ty: words,
        value: or_nobody(
          cell(Host, "Payout", "name", his_name, hops=[
            { via: "twin", to: "User", maybe: true, now: false, },
          ]),
        ),
        anew: None,
      }
    // What several have said of it, the last of whom is Dan.
    "nods" =>
      { name, ty: Opt(words), value: host("nods", Opt(words)), anew: None, }
    // The same, where it is asked whether the payout still counts, which goes by the name.
    "counts" =>
      {
        name,
        ty: words,
        value: Apply(If, [
          IsLive(if_named("Ann"), IdOf(Host)),
          Lit(Of(words, Text("Ann"))),
          Apply(If, [
            IsLive(if_named("Anna"), IdOf(Host)),
            Lit(Of(words, Text("Anna"))),
            Lit(Of(words, Text("nobody"))),
          ]),
        ]),
        anew: None,
      }
    "personal" => { name, ty: his_name, value: of_owner, anew: None, }
    _ =>
      {
        name: "amount",
        ty: Decimal(18, 2),
        value: host("amount", Decimal(18, 2)),
        anew: None,
      }
  }
}

///|
fn telling(sends : Array[String], asks_back : Bool) -> @plan.Program {
  let whose = (from, hops) => {
    [
      @plan.OwnerPlan::{
        path: { from, hops, column: "owner", ty: Id("User"), },
        to: "User",
        shared: false,
        once: true,
      },
    ]
  }
  let program : @plan.Program = {
    ..application,
    entities: [
      {
        ..user,
        columns: [
          user.columns[0],
          user.columns[1],
          column(
            "state",
            OneOf(["Active", "Stopped", "Left"]),
            State({
              all: ["Active", "Stopped", "Left"],
              born: ["Active"],
              next: [("Active", ["Stopped", "Left"])],
              erases: ["Left"],
              said_erases: true,
            }),
          ),
          column("twin", Opt(Id("User")), Kept(Ok(Null))),
          column("ending", his_name, Tail("name", 2)),
        ],
      },
      {
        ..payout,
        columns: [
          ..payout.columns,
          column("memo", Opt(words), Kept(Ok(Null))),
          column("said", Opt(words), Derived),
          column("his", his_name, Derived, owners=whose("Payout", [])),
          column("twin", Opt(Id("User")), Derived),
          column("nods", Opt(words), Derived),
        ],
      },
      {
        name: "Word",
        columns: [
          column("payout", Id("Payout"), Link),
          column("nth", Int, Mutable),
          column(
            "says",
            his_name,
            Mutable,
            owners=whose("Word", [
              { via: "payout", to: "Payout", maybe: false, now: false, },
            ]),
          ),
        ],
        projects: None,
      },
      {
        name: "Nod",
        columns: [
          column("payout", Id("Payout"), Link),
          column("owner", Id("User"), Link),
          column("nth", Int, Mutable),
          column("says", his_name, Mutable, owners=whose("Nod", [])),
        ],
        projects: None,
      },
    ],
    limits: ["User", "Payout", "Word", "Nod"].map(entity => @plan.LimitsPlan::{
      entity,
      aparts: [],
      keys: [],
      gates: [],
      checks: [],
      one_of: [],
      on_remove: Map([]),
      sequences: [],
    }),
    derived: [
      {
        entity: "Payout",
        column: "his",
        formula: Lookup({
          from: "Payout",
          hops: [{ via: "owner", to: "User", maybe: false, now: false, }],
          column: "name",
          ty: his_name,
        }),
        source: "User",
        by: Refers("owner"),
        where_: Lit(Bool(true)),
      },
      {
        entity: "Payout",
        column: "said",
        formula: Latest(
          value=or_nobody(cell(Line, "Word", "says", his_name)),
          by=cell(Line, "Word", "nth", Int),
        ),
        source: "Word",
        by: Refers("payout"),
        where_: Lit(Bool(true)),
      },
      {
        entity: "Payout",
        column: "twin",
        formula: Lookup({
          from: "Payout",
          hops: [{ via: "owner", to: "User", maybe: false, now: false, }],
          column: "twin",
          ty: Opt(Id("User")),
        }),
        source: "User",
        by: Refers("owner"),
        where_: Lit(Bool(true)),
      },
      {
        entity: "Payout",
        column: "nods",
        formula: Latest(
          value=or_nobody(cell(Line, "Nod", "says", his_name)),
          by=cell(Line, "Nod", "nth", Int),
        ),
        source: "Nod",
        by: Refers("payout"),
        where_: Lit(Bool(true)),
      },
    ],
    asks: [
      pay_out,
      {
        ..ask("Leave", anybody, []),
        steps: [
          step(
            "leaves",
            "User",
            At(
              ById(
                MineId,
                missing=Some(Refuse(refusal("not_found", status=404))),
              ),
            ),
            [moves(["Active"], "Left")],
          ),
        ],
      },
    ],
    wires: [
      {
        on: Born("Payout"),
        steps: [
          step("notes", "Payout", At(OwnRow), [
            Set(put("memo", or_nobody(of_owner))),
          ]),
        ],
        after: [],
      },
    ],
    processes: [
      {
        ..send_payout,
        sends: ["amount", ..sends].map(sends_of),
        times: 4,
        look_up: if asks_back {
          Every(30_000L)
        } else {
          Never("nobody can tell")
        },
      },
    ],
    timers: [],
    fingerprint: "telling \{sends.join(" ")} \{asks_back}",
  }
  let roots = @locks.roots(program)
  { ..program, roots, doors: @locks.doors(roots), }
}

///|
async fn goes(bench : @trial.Bench, who : String) -> Unit {
  ignore(
    @engine.dispatch(
      bench.engine,
      Asked(interaction="Leave", by=by_user(who), cells=Map([]), seen=Map([])),
    ),
  )
}

///|
async fn without_references(bench : @trial.Bench) -> Unit {
  let driver = bench.engine.env.driver
  if driver.dialect() is Sqlite {
    return sql(bench, "PRAGMA foreign_keys = OFF")
  }
  for
    row in driver.query(
      "SELECT c.conrelid::regclass::text, c.conname::text FROM pg_constraint c WHERE c.contype = 'f' AND c.connamespace = current_schema()::regnamespace",
      [],
    ) {
    if row.values is [Text(table), Text(name)] {
      sql(bench, "ALTER TABLE \{table} DROP CONSTRAINT \"\{name}\"")
    }
  }
}

///|
/// What a payout of Ann's is told of, attempt after attempt. Each of `between` is done to it in turn, and
/// after it as many attempts are made as it takes.
priv enum Then {
  /// The other side is asked, and does not answer.
  Tries
  /// Ann goes, and what is hers.
  Leaves
  /// The two at one moment.
  TriesAndLeaves
  /// She goes, and nothing tells any more when that was.
  LeftSomeTime
  /// Cat does, whose payout it is not.
  CatLeaves
  /// She is called something else, and so is what was said last.
  Renamed
  /// The row the name is in is removed, which the database has to be made to allow: as long as it is
  /// referred to it stays, or whatever refers to it goes with it.
  NoRow
  /// That is, as it does go: the payout too.
  NoHost
}

///|
async fn told_of(
  name : String,
  sends : Array[String],
  between : Array[Then],
  asks_back~ : Bool = true,
) -> Array[Array[String]] {
  let out = []
  let program = telling(sends, asks_back)
  @trial.on_both("outside_taken_\{name}", program, codes, async fn(bench) {
    bench.seed([
      (
        "User",
        "ann",
        {
          "name": Text("Ann"),
          "account": Text("secret-Ann"),
          "state": Text("Active"),
        },
      ),
      (
        "User",
        "cat",
        {
          "name": Text("Cat"),
          "account": Text("secret-Cat"),
          "state": Text("Active"),
        },
      ),
      (
        "User",
        "dan",
        {
          "name": Text("Dan"),
          "account": Text("secret-Dan"),
          "state": Text("Active"),
        },
      ),
    ])
    let sent : Array[String] = []
    let one = @outside.Worker::new(bench.engine, name="one", [
      {
        process: "SendPayout",
        send: it => {
          sent.push("\{it.attempt} \{@text.json_text(it.content)}")
          raise Away
        },
        look_up: if asks_back {
          Some(_ => {
            sent.push("asked what became of it")
            raise Away
          })
        } else {
          None
        },
      },
    ])
    // Each is his own twin, which can only be said once he is there.
    sql(bench, "UPDATE \"User\" SET \"twin\" = \"id\"")
    let row = pays_out(bench, 1250L)
    bench.seed(
      [
        (
          "Word",
          "w",
          { "payout": Text(row.id), "nth": Int(1L), "says": Text("Ann, soon") },
        ),
        ..["dan", "ann", "dan"].mapi((i, who) => {
          (
            "Nod",
            "n\{i}",
            (
              {
                "payout": Text(row.id),
                "owner": Text(who),
                "nth": Int(i.to_int64()),
                "says": Text("\{who} says yes"),
              } : @plan.Cells),
          )
        }),
      ],
    )
    for then in between {
      bench.clock.pass(1L)
      match then {
        Tries => {
          ignore(one.deliver_round(@run.Halt::new()))
          bench.clock.pass(30_000L)
        }
        Leaves => goes(bench, "ann")
        TriesAndLeaves => {
          ignore(one.deliver_round(@run.Halt::new()))
          goes(bench, "ann")
          bench.clock.pass(30_000L)
        }
        LeftSomeTime => {
          goes(bench, "ann")
          sql(
            bench,
            "UPDATE \{@names.kernel_table(Erasing)} SET \"event\" = 'gone'",
          )
        }
        CatLeaves => goes(bench, "cat")
        Renamed => {
          sql(
            bench, "UPDATE \"User\" SET \"name\" = 'Anna', \"ending\" = 'na' WHERE \"id\" = 'ann'",
          )
          sql(bench, "UPDATE \"Payout\" SET \"said\" = 'Anna, soon'")
        }
        NoRow => {
          without_references(bench)
          sql(bench, "DELETE FROM \"User\" WHERE \"id\" = 'ann'")
        }
        NoHost => {
          sql(bench, "DELETE FROM \"Word\"")
          sql(bench, "DELETE FROM \"Nod\"")
          sql(bench, "DELETE FROM \"Payout\"")
        }
      }
      // Whatever becomes of it, it is not in the request.
      let kept = bench.engine.env.driver
        .query("SELECT \"content\" FROM \{@names.kernel_table(Request)}", [])
        .map(r => @debug.to_string(r.values))
        .join("")
      if kept.contains("Ann") {
        fail("the request has it: \{kept}")
      }
    }
    let ends = sent.copy()
    ends.push("\{state_of(bench, row)}")
    ends.append(
      bench.engine.env.driver
      .query("SELECT \"step\" FROM \{@names.kernel_table(Request)}", [])
      .map(r => if r.get_at(0) is Some(Text(step)) { step } else { "" }),
    )
    ends.append(
      @outside.leftovers(bench.engine, by=by_user("dan")).map(l => {
        "\{l.at} \{l.why}"
      }),
    )
    out.push(ends)
  }) catch {
    @trial.On(dialect, @run.Stop::Broken(why)) =>
      fail("on \{@debug.to_string(dialect)}: broken: \{why}")
    err => fail(@debug.to_string(err))
  }
  out
}

///|
/// The same on both databases; PostgreSQL only where the address of one is given.
fn all_are(got : Array[Array[String]], wanted : Array[String]) -> Unit raise {
  assert_true(got.length() > 0)
  for one in got {
    assert_eq(one, wanted)
  }
}

///|
/// One item is sent besides the amount, and this is all that is seen of it.
fn attempt(nth : Int32, item : String, value : String) -> String {
  "\{nth} {\"amount\":\"12.50\",\"\{item}\":\"\{value}\"}"
}

///|
/// What each of the items says of Ann, and what is no more than her name as it is kept.
let items : Array[(String, String)] = [
  ("taken", "Ann"),
  ("said", "Ann, soon"),
  ("looked", "Ann"),
  ("counts", "Ann"),
  ("personal", "Ann"),
  ("tail", "nn"),
  ("by_way", "Ann"),
  ("nods", "dan says yes"),
]

///|
async test "it is sent, and the same again, and the request never has it" {
  for one in [..items, ("memo", "Ann")] {
    let (item, says) = one
    all_are(told_of("same_\{item}", [item], [Tries, Tries]), [
      attempt(1, item, says),
      attempt(2, item, says),
      "Asking",
      "asked",
    ])
  }
}

///|
async test "whoever was erased before anything was sent is told of as the author has said, each time" {
  for item in ["taken", "said", "looked", "counts", "tail", "by_way"] {
    all_are(told_of("before_\{item}", [item], [Leaves, Tries, Tries]), [
      attempt(1, item, "nobody"),
      attempt(2, item, "nobody"),
      "Asking",
      "asked",
    ])
  }
}

///|
async test "whoever is erased after it was sent is not told of as somebody else under the same key" {
  for one in items {
    let (item, says) = one
    let steps = [Then::Tries, Leaves, Tries]
    // Of several any counts, for which of them it was cannot be told any more.
    // The same as of personal data: it is asked what became of it; or, where nobody can be asked, it is
    // left, and somebody is told.
    all_are(told_of("after_\{item}", [item], steps), [
      attempt(1, item, says),
      "asked what became of it",
      "Asking",
      "asked",
    ])
    all_are(told_of("after_never_\{item}", [item], steps, asks_back=false), [
      attempt(1, item, says),
      "Asking",
      "left",
      "SendPayout content_erased",
    ])
  }
}

///|
/// Then what was sent may have said something else, so it is taken as if it had.
async test "whoever is erased at the moment it was sent, or nobody knows when, was erased after it" {
  for
    then in [
      ("at_once", [Then::TriesAndLeaves, Tries]),
      ("some_time", [Tries, LeftSomeTime, Tries]),
    ] {
    all_are(told_of("after_\{then.0}", ["taken"], then.1), [
      attempt(1, "taken", "Ann"),
      "asked what became of it",
      "Asking",
      "asked",
    ])
  }
}

///|
async test "what a rule wrote into a column stays what it was, so it is sent again" {
  all_are(
    told_of("memo_after", ["memo"], [Tries, Leaves, Tries], asks_back=false),
    [attempt(1, "memo", "Ann"), attempt(2, "memo", "Ann"), "Asking", "asked"],
  )
}

///|
async test "that somebody else is erased changes nothing" {
  for one in items {
    let (item, says) = one
    all_are(
      told_of("cat_\{item}", [item], [Tries, CatLeaves, Tries], asks_back=false),
      [attempt(1, item, says), attempt(2, item, says), "Asking", "asked"],
    )
  }
}

///|
async test "two attempts differ where the rows have changed between them, as with personal data" {
  for one in items {
    let (item, says) = one
    let then = match item {
      "said" => "Anna, soon"
      "tail" => "na"
      "nods" => says
      _ => "Anna"
    }
    all_are(told_of("renamed_\{item}", [item], [Tries, Renamed, Tries]), [
      attempt(1, item, says),
      attempt(2, item, then),
      "Asking",
      "asked",
    ])
  }
}

///|
async test "where the row is gone it is as with personal data, and nothing stands in for it" {
  for item in ["taken", "looked", "counts", "personal"] {
    // Nothing was sent, so it has failed.
    all_are(told_of("no_row_\{item}", [item], [NoRow, Tries]), [
      "Refused", "answered",
    ])
    let steps = [Then::Tries, NoRow, Tries]
    all_are(told_of("no_row_after_\{item}", [item], steps), [
      attempt(1, item, "Ann"),
      "asked what became of it",
      "Asking",
      "asked",
    ])
    all_are(told_of("no_row_never_\{item}", [item], steps, asks_back=false), [
      attempt(1, item, "Ann"),
      "Asking",
      "left",
      "SendPayout content_erased",
    ])
  }
  for one in items {
    let (item, says) = one
    all_are(told_of("no_host_\{item}", [item], [Tries, NoHost, Tries]), [
      attempt(1, item, says),
      "gone",
      "left",
    ])
  }
}
