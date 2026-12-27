// What a rule or a formula takes out of personal data and puts into a plain column: by each way there is to
// write one, each in an application of its own. In the row it stands, and nowhere else.

///|
/// One of these ways: what `Stamp` does, and `Copy` after it; the columns that are computed; and which are
/// on record only as having changed, besides those whose type says so.
priv struct Way {
  name : String
  stamps : Array[@plan.StepPlan]
  copies : Array[@plan.StepPlan]
  derived : Array[@plan.DerivedPlan]
  hidden : Array[String]
}

///|
/// Of a name; `Barnaby` is in it.
let a_name : @plan.Ast = taken_from(
  cell(Event, "Stamp", "name", Personal(Text(1, 100), on_record=false), hops=[
    hop("who", "User"),
  ]),
)

///|
fn taken_from(value : @plan.Ast) -> @plan.Ast {
  Apply(OrErased, [value, Lit(Text("nobody any more"))])
}

///|
fn of_stamp(column : String, ty : @plan.TypePlan) -> @plan.Ast {
  cell(Event, "Stamp", column, ty)
}

///|
let new_card : Array[@plan.EffectPlan] = [
  Born(entity="Card", [
    put("owner", of_stamp("who", Id("User"))),
    put("title", a_name),
    put("plain", of_stamp("plain", words)),
  ]),
]

///|
let the_card : @plan.HostPlan = At(
  ById(
    of_stamp("card", Opt(Id("Card"))),
    missing=Some(Refuse(refusal("not_found"))),
  ),
)

///|
/// A note on the card, with what is personal on it.
let notes_down : @plan.StepPlan = step("notes", "Card", the_card, [
  Born(entity="Note", [
    put("card", IdOf(Host)),
    put("says", of_stamp("word", private_words)),
    put("score", of_stamp("score", Personal(Int, on_record=false))),
  ]),
  Set(put("plain", of_stamp("plain", words))),
])

///|
/// Into a second column goes what stands in the first.
let copied : Array[@plan.StepPlan] = [
  step(
    "copies",
    "Card",
    At(
      ById(
        cell(Event, "Copy", "card", Id("Card")),
        missing=Some(Refuse(refusal("not_found"))),
      ),
    ),
    [Set(put("copy", cell(Host, "Card", "title", words)))],
  ),
]

///|
fn ways_to_write() -> Array[Way] {
  let births = (name : String, find : @plan.FindPlan) => {
    name,
    stamps: [
      step(name, "Card", At(find), [
        Set(put("n", Apply(Add, [cell(Host, "Card", "n", Int), Lit(Int(1L))]))),
      ]),
    ],
    copies: copied,
    derived: [],
    hidden: ["Card copy", "Card title"],
  }
  let card = of_stamp("card", Opt(Id("Card")))
  let not_found : @plan.ThenPlan = Refuse(refusal("not_found"))
  let whose = put("owner", of_stamp("who", Id("User")))
  let computed = (name : String, column : String, formula : @plan.FormulaPlan) => {
    name,
    stamps: [notes_down],
    copies: [],
    derived: [
      {
        entity: "Card",
        column,
        formula,
        source: "Note",
        by: Refers("card"),
        where_: Lit(Bool(true)),
      },
    ],
    hidden: ["Card \{column}"],
  }
  let says = taken_from(cell(Line, "Note", "says", private_words))
  let nth = cell(Line, "Note", "nth", Int)
  [
    {
      name: "set",
      stamps: [
        step("sets", "Card", the_card, [
          Set(put("title", a_name)),
          Set(put("plain", of_stamp("plain", words))),
        ]),
      ],
      copies: copied,
      derived: [],
      hidden: ["Card copy", "Card title"],
    },
    {
      name: "given",
      stamps: [
        step("gives", "Card", the_card, [
          SetIfGiven(
            put(
              "title",
              taken_from(
                of_stamp("given", Personal(Edit(words), on_record=false)),
              ),
            ),
          ),
          Set(put("plain", of_stamp("plain", words))),
        ]),
      ],
      copies: copied,
      derived: [],
      hidden: ["Card copy", "Card title"],
    },
    {
      name: "arm",
      stamps: [
        step(
          "arm",
          "User",
          At(ById(of_stamp("who", Id("User")), missing=Some(not_found))),
          new_card,
        ),
      ],
      copies: copied,
      derived: [],
      hidden: ["Card copy", "Card title"],
    },
    births("by_id_missing", ById(card, missing=Some(Apply(new_card)))),
    births(
      "nobody",
      ByMaybe(card, none=Apply(new_card), missing=Some(not_found)),
    ),
    births(
      "maybe_missing",
      ByMaybe(card, none=not_found, missing=Some(Apply(new_card))),
    ),
    births("by_key_missing", ByKey(key=0, [whose], missing=Apply(new_card))),
    births(
      "or_born",
      OrBorn(key=0, [whose], rest=[
        put("title", a_name),
        put("plain", of_stamp("plain", words)),
      ]),
    ),
    computed("latest", "said", Latest(value=says, by=nth)),
    computed("earliest", "said", Earliest(value=says, by=nth)),
    computed(
      "sum",
      "sum",
      Sum(
        Apply(OrErased, [
          cell(Line, "Note", "score", Personal(Int, on_record=false)),
          Lit(Int(0L)),
        ]),
      ),
    ),
    // First into his own row, and from there, when he calls, into another.
    {
      name: "his_own",
      stamps: [
        step(
          "calls him",
          "User",
          At(ById(of_stamp("who", Id("User")), missing=Some(not_found))),
          [Set(put("alias", a_name))],
        ),
        step("sets", "Card", the_card, [
          Set(put("plain", of_stamp("plain", words))),
        ]),
      ],
      copies: [
        step(
          "copies",
          "Card",
          At(
            ById(
              cell(Event, "Copy", "card", Id("Card")),
              missing=Some(not_found),
            ),
          ),
          [
            Set(
              put(
                "copy",
                Mine({
                  from: "User",
                  hops: [],
                  column: "alias",
                  ty: Opt(words),
                }),
              ),
            ),
          ],
        ),
      ],
      derived: [],
      hidden: ["Card copy", "User alias"],
    },
    {
      name: "lookup",
      stamps: [
        step("sets", "Card", the_card, [
          Set(put("title", a_name)),
          Set(put("plain", of_stamp("plain", words))),
        ]),
      ],
      // Computed out of what was written, which stands in no row, and written again out of that.
      copies: [
        step(
          "copies",
          "Note",
          Each({
            within: "card",
            anchor: "Card",
            of: cell(Event, "Copy", "card", Id("Card")),
            missing: Some(refusal("not_found")),
            if_none: None,
            where_: Lit(Bool(true)),
            order: Unsaid,
            order_from: None,
            take: None,
            with_new: None,
            shut: Unsaid,
          }),
          [Set(put("echo", cell(Host, "Note", "heading", words)))],
        ),
      ],
      derived: [
        {
          entity: "Note",
          column: "heading",
          formula: Lookup({
            from: "Note",
            hops: [hop("card", "Card")],
            column: "title",
            ty: words,
          }),
          source: "Card",
          by: Refers("card"),
          where_: Lit(Bool(true)),
        },
      ],
      hidden: ["Card title", "Note echo"],
    },
  ]
}

///|
/// `replays`: a card is given back to whoever makes it once more, so it keeps what it was born with.
fn stamping(way : Way, replays : Bool) -> @plan.Program {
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
  let derived = (entity : String, column : String) => {
    way.derived.iter().any(d => d.entity == entity && d.column == column)
  }
  let either = (entity, name, ty) => {
    column(
      name,
      ty,
      if derived(entity, name) {
        Derived
      } else {
        Kept(Ok(Null))
      },
    )
  }
  whole({
    ..@plan.Program::empty(),
    entities: [
      {
        ..left_behind,
        columns: [
          ..left_behind.columns,
          column("alias", Opt(words), Kept(Ok(Null))),
        ],
      },
      {
        name: "Card",
        columns: [
          column("owner", Id("User"), Link),
          column("title", words, Mutable),
          column("plain", Opt(words), Kept(Ok(Null))),
          column("copy", Opt(words), Kept(Ok(Null))),
          column("n", Int, Kept(Ok(Int(0L)))),
          either("Card", "said", Opt(words)),
          if derived("Card", "sum") {
            column("sum", Int, Derived)
          } else {
            column("sum", Int, Kept(Ok(Int(0L))))
          },
        ],
        projects: None,
      },
      {
        name: "Note",
        columns: [
          column("card", Id("Card"), Link),
          column("nth", Int, Kept(Ok(Int(0L)))),
          column(
            "says",
            private_words,
            Fixed,
            owners=of_the_owner("Note", [hop("card", "Card")]),
          ),
          column(
            "score",
            Personal(Int, on_record=false),
            Fixed,
            owners=of_the_owner("Note", [hop("card", "Card")]),
          ),
          either(
            "Note",
            "heading",
            if derived("Note", "heading") {
              words
            } else {
              Opt(words)
            },
          ),
          column("echo", Opt(words), Kept(Ok(Null))),
        ],
        projects: None,
      },
    ],
    limits: [
      limits("User"),
      limits("Card", keys=[
        {
          columns: ["owner"],
          while_: None,
          or_refuse: refusal("one_each"),
          replays,
          gives_back: [],
          pair: false,
          itself: None,
        },
      ]),
      limits("Note", on_remove=Map([("card", RemoveToo)])),
    ],
    derived: way.derived,
    asks: [
      ask(
        "Stamp",
        [
          item("who", Id("User")),
          item("card", Opt(Id("Card"))),
          item("plain", words),
          { ..item("word", private_words), owners: his("Stamp"), },
          {
            ..item("score", Personal(Int, on_record=false)),
            owners: his("Stamp"),
          },
          {
            ..item("given", Personal(Edit(words), on_record=false)),
            owners: his("Stamp"),
          },
        ],
        way.stamps,
      ),
      ask("Copy", [item("card", Id("Card"))], way.copies),
      ask("Wipe", [item("card", Id("Card"))], [
        step(
          "wipes",
          "Card",
          At(
            ById(
              cell(Event, "Wipe", "card", Id("Card")),
              missing=Some(Refuse(refusal("not_found"))),
            ),
          ),
          [
            Set(put("title", Lit(Of(words, Text("wiped"))))),
            Set(put("copy", Lit(NoValue))),
            Set(put("plain", Lit(NoValue))),
          ],
        ),
      ]),
    ],
    fingerprint: "stamping \{way.name} \{replays}",
  })
}

///|
fn his(from : String) -> Array[@plan.OwnerPlan] {
  [
    {
      path: { from, hops: [], column: "who", ty: Id("User"), },
      to: "User",
      shared: false,
      once: true,
    },
  ]
}

///|
async test "whichever way it is written, what was taken out of personal data stands in the row alone" {
  for way in ways_to_write() {
    for replays in [false, true] {
      let name = "taken_\{way.name}_\{replays}"
      @trial.on_both(name, stamping(way, replays), Map([]), async fn(bench) {
        plainly(async fn() { stamps_and_wipes(bench, way, replays) })
      }) catch {
        error => fail("\{name}: \{@debug.to_string(error)}")
      }
    }
  }
}

///|
async fn stamps_and_wipes(
  bench : @trial.Bench,
  way : Way,
  replays : Bool,
) -> Unit {
  let engine = bench.engine
  bench.seed([in_the_attic[0], in_the_attic[1]])
  let there = way.name
    is ("set" | "given" | "latest" | "earliest" | "sum" | "his_own" | "lookup")
  if there {
    bench.seed([
      ("Card", "c", cells([("owner", Text("ann")), ("title", Text("t"))])),
    ])
  }
  if way.name == "lookup" {
    bench.seed([
      (
        "Note",
        "n",
        cells([
          ("card", Text("c")),
          ("says", Text("Quixotic")),
          ("score", Int(-77123L)),
        ]),
      ),
    ])
  }
  let card : @plan.Value = if there {
    Text("c")
  } else if way.name is ("by_id_missing" | "maybe_missing") {
    Text("nowhere")
  } else {
    Null
  }
  let heard : Map[String, String] = Map([])
  let hears = async fn(cause) {
    let (what, _) = on_record(
      record_of(engine, @engine.dispatch(engine, cause)),
    )
    for at, what in what {
      let parts = at.split(" ").map(p => p.to_owned()).to_array()
      if parts is [entity, _, column] {
        let at = "\{entity} \{column}"
        heard[at] = "\{heard.get(at).unwrap_or("")}[\{what}]"
      }
    }
  }
  hears(
    asks_for("Stamp", [
      ("who", Text("bob")),
      ("card", card),
      ("plain", Text("in the open")),
      ("word", Text("Quixotic")),
      ("score", Int(-77123L)),
      ("given", One(cells([("to", Text("Vermilion"))]))),
    ]),
  )
  let stands = @debug.to_string(bench.table("Card").length())
  // None of them can be part of an id: those are digits and the letters up to f, drawn anew each time.
  let taken = ["Barnaby", "Quixotic", "Vermilion", "-77123"]
  let cards = bench.table("Card")
  guard cards is [one] else { fail("there are \{stands} cards") }
  let who = if way.name == "his_own" { "bob" } else { "ann" }
  hears(asks_for("Copy", who~, [("card", Text(one.key.id))]))
  // It is there, or nothing is shown by this.
  for at in way.hidden {
    let parts = at.split(" ").map(p => p.to_owned()).to_array()
    let text = @debug.to_string(
      bench.table(parts[0]).map(r => r.cells.get(parts[1])),
    )
    assert_true(taken.iter().any(t => text.contains(t)), msg="\{at}: \{text}")
  }
  let born_as = engine.env.driver
    .query("SELECT * FROM \"Card\"", [])
    .map(r => r.get("_born_as"))
  let told = @debug.to_string(born_as)
  assert_eq(told.contains("in the open"), replays && !there, msg=told)
  says_none(told, taken)
  hears(asks_for("Wipe", [("card", Text(one.key.id))]))
  says_none(besides(engine, ["User", "Card", "Note", "_Personal_"]), taken)
  let hidden = []
  for at, what in heard {
    if what.contains("hidden") && !(at is ("Note says" | "Note score")) {
      hidden.push(at)
    }
  }
  hidden.sort()
  let wanted = way.hidden.copy()
  wanted.sort()
  assert_eq(hidden, wanted)
  // And no more is hidden than has to be.
  let plain = heard.get("Card plain").unwrap_or("")
  assert_true(plain.contains("in the open"), msg=plain)
}
