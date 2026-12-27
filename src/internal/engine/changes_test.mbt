// The record of what has changed is held against the database itself: all rows before a dispatch and all
// rows after it, and what is on record is what lies between the two, cell for cell, and by the rules that
// did it.

///|
/// Somebody has a crate, and in it are parts. `Found` makes a crate, and the crate a part; `Stir` does
/// to a crate whatever it is told, several rules at once; `Clear` takes the crate away with all in it.
let crates : @plan.Program = {
  let said = (name : String, ty : @plan.TypePlan) => {
    cell(Event, "Stir", name, ty)
  }
  let when = (name : String, n : Int64) => {
    @plan.GuardPlan::When(same(said(name, Int), number(n)))
  }
  let the_crate = said("crate", Id("Crate"))
  let its = (ask : String) => {
    @plan.HostPlan::At(
      ById(
        cell(Event, ask, "crate", Id("Crate")),
        missing=Some(Refuse(refusal("not_found"))),
      ),
    )
  }
  let if_there = (ask : String) => {
    @plan.HostPlan::At(
      ById(
        cell(Event, ask, "crate", Id("Crate")),
        missing=Some(Skip(Some("it is gone"))),
      ),
    )
  }
  let does = (
    name : String,
    entity : String,
    host : @plan.HostPlan,
    if_ : @plan.GuardPlan,
    effects : Array[@plan.EffectPlan],
  ) => @plan.StepPlan::{
    ..step(name, entity, host, []),
    arms: [
      { if_, then: Apply(effects), },
      { if_: Otherwise, then: Skip(Some("not told to")), },
    ],
  }
  let in_line = (place : Int32, step : @plan.StepPlan) => {
    ..step,
    turns: turns_at(place),
  }
  // Two that turn it the same way, of which only one is done, and others that go by what they have done:
  // the one that is done has its turn among those in line.
  let turns = (
    name : String,
    place : Int32,
    n : Int64,
    from : String,
    to : String,
  ) => {
    in_line(
      place,
      does(name, "Crate", its("Stir"), when("turn", n), [
        Moves(
          column="state",
          from=[from],
          to~,
          or_refuse=Some(refusal("stands")),
        ),
      ]),
    )
  }
  let parts = (where_ : @plan.Ast) => {
    @plan.HostPlan::Each({
      within: "crate",
      anchor: "Crate",
      of: the_crate,
      missing: Some(refusal("not_found")),
      if_none: None,
      where_,
      order: Unsaid,
      order_from: None,
      take: None,
      with_new: None,
      shut: Unsaid,
    })
  }
  let born_part = (
    crate : @plan.Ast,
    n : @plan.Ast,
    at : @plan.Ast,
    says : String,
  ) => {
    @plan.EffectPlan::Born(entity="Part", [
      put("crate", crate),
      put("n", n),
      put("at", at),
      put("says", Lit(Of(private_words, Text(says)))),
    ])
  }
  let of_line = cell(Line, "Part", "n", Int)
  let derived = (name : String, formula : @plan.FormulaPlan) => @plan.DerivedPlan::{
    entity: "Crate",
    column: name,
    formula,
    source: "Part",
    by: Refers("crate"),
    where_: yes,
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
  whole({
    ..@plan.Program::empty(),
    entities: [
      {
        ..left_behind,
        columns: [..left_behind.columns, column("shut", Int, Derived)],
      },
      {
        name: "Crate",
        columns: [
          column("owner", Id("User"), Link),
          column("note", Int, Mutable),
          column("label", Opt(words), Kept(Ok(Null))),
          column("flag", Bool, Kept(Ok(Bool(false)))),
          column("data", Opt(Json), Kept(Ok(Null))),
          column("price", Decimal(12, 2), Kept(Ok(Int(0L)))),
          column(
            "word",
            Opt(private_words),
            Kept(Ok(Null)),
            owners=of_the_owner("Crate", []),
          ),
          column("pin", Opt(hidden_pin), Kept(Ok(Null))),
          column("was_shut", Bool, Kept(Ok(Bool(false)))),
          column("count", Int, Derived),
          column("sum", Int, Derived),
          column("last", Opt(Int), Derived),
          state("state", ["Open", "Shut"], ["Open"], [
            ("Open", ["Shut"]),
            ("Shut", ["Open"]),
          ]),
        ],
        projects: None,
      },
      {
        name: "Part",
        columns: [
          column("crate", Id("Crate"), Link),
          column("n", Int, Mutable),
          column("at", Int, Fixed),
          column("up", Int, Kept(Ok(Int(0L)))),
          column(
            "says",
            private_words,
            Fixed,
            owners=of_the_owner("Part", [hop("crate", "Crate")]),
          ),
        ],
        projects: None,
      },
    ],
    limits: [
      limits("User"),
      limits("Crate"),
      limits("Part", on_remove=Map([("crate", RemoveToo)])),
    ],
    derived: [
      derived("count", Count),
      derived("sum", Sum(of_line)),
      {
        entity: "User",
        column: "shut",
        formula: Count,
        source: "Crate",
        by: Refers("owner"),
        where_: same(
          cell(Line, "Crate", "state", OneOf(["Open", "Shut"])),
          Lit(Choice("Shut")),
        ),
      },
      derived("last", Latest(value=of_line, by=cell(Line, "Part", "at", Int))),
    ],
    asks: [
      ask("Found", [item("whom", Id("User")), item("n", Int)], [
        step(
          "founds",
          "User",
          At(
            ById(
              cell(Event, "Found", "whom", Id("User")),
              missing=Some(Refuse(refusal("not_found"))),
            ),
          ),
          [
            Born(entity="Crate", [
              put("owner", cell(Event, "Found", "whom", Id("User"))),
              put("note", cell(Event, "Found", "n", Int)),
              put("state", Lit(Choice("Open"))),
            ]),
          ],
        ),
      ]),
      ask(
        "Stir",
        [
          item("crate", Id("Crate")),
          item("one", Int),
          item("two", Int),
          item("later", Int),
          item("turn", Int),
          item("cells", Int),
          item("part", Int),
          item("all", Int),
          item("n", Int),
          item("at", Int),
          item("label", Opt(words)),
          item("flag", Bool),
          item("data", Opt(Json)),
          item("price", Decimal(12, 2)),
          {
            ..item("word", Opt(private_words)),
            owners: of_the_owner("Stir", [hop("crate", "Crate")]),
          },
          item("pin", Opt(hidden_pin)),
        ],
        [
          in_line(
            1,
            does("one", "Crate", its("Stir"), when("one", 1L), [
              Set(put("note", number(9L))),
            ]),
          ),
          // The same cell, and the same value: whoever comes second finds it done.
          in_line(
            2,
            does("two", "Crate", its("Stir"), when("two", 1L), [
              Set(put("note", number(9L))),
            ]),
          ),
          turns("turns", 4, 1L, "Open", "Shut"),
          turns("turns too", 5, 1L, "Open", "Shut"),
          turns("turns back", 6, 2L, "Shut", "Open"),
          in_line(7, {
            ..step("sees", "Crate", its("Stir"), []),
            arms: [
              {
                if_: When(
                  same(
                    cell(Host, "Crate", "state", OneOf(["Open", "Shut"])),
                    Lit(Choice("Shut")),
                  ),
                ),
                then: Apply([Set(put("was_shut", yes))]),
              },
              { if_: Otherwise, then: Skip(Some("it is open")), },
            ],
          }),
          does("cells", "Crate", its("Stir"), when("cells", 1L), [
            Set(put("label", said("label", Opt(words)))),
            Set(put("flag", said("flag", Bool))),
            Set(put("data", said("data", Opt(Json)))),
            Set(put("price", said("price", Decimal(12, 2)))),
            Set(put("word", said("word", Opt(private_words)))),
            Set(put("pin", said("pin", Opt(hidden_pin)))),
          ]),
          in_line(
            8,
            does("grows", "Part", parts(yes), when("all", 1L), [
              Set(put("n", plus(cell(Host, "Part", "n", Int), number(1L)))),
            ]),
          ),
          in_line(
            9,
            does(
              "sheds",
              "Part",
              parts(Apply(Less, [of_line, said("n", Int)])),
              when("all", 2L),
              [Remove],
            ),
          ),
          // Some are gone already by the other, and some it takes away alone.
          in_line(
            10,
            does(
              "culls",
              "Part",
              parts(Apply(Less, [number(1L), of_line])),
              when("all", 2L),
              [Remove],
            ),
          ),
          // The new one is none of those that were there.
          in_line(
            11,
            does("puts", "Crate", its("Stir"), when("part", 1L), [
              born_part(the_crate, said("n", Int), said("at", Int), "Quixotic"),
            ]),
          ),
          in_line(
            3,
            does("later", "Crate", its("Stir"), when("later", 1L), [
              Set(put("note", said("n", Int))),
            ]),
          ),
        ],
      ),
      ask("Clear", [item("crate", Id("Crate"))], [
        in_line(1, step("clears", "Crate", if_there("Clear"), [Remove])),
        in_line(2, step("clears too", "Crate", if_there("Clear"), [Remove])),
      ]),
      ask("Leave", [], [
        step(
          "leaves",
          "User",
          At(ById(MineId, missing=Some(Refuse(refusal("not_found"))))),
          [
            Moves(
              column="standing",
              from=["Active"],
              to="Left",
              or_refuse=Some(refusal("gone")),
            ),
          ],
        ),
      ]),
    ],
    wires: [
      {
        on: Born("Crate"),
        steps: [
          step("first", "Crate", At(OwnRow), [
            born_part(
              IdOf(Event),
              cell(Event, "Crate", "note", Int),
              number(0L),
              "Vermilion",
            ),
          ]),
        ],
      },
      {
        on: Born("Part"),
        steps: [
          in_line(
            1,
            step("fills", "Part", At(OwnRow), [Set(put("up", number(1L)))]),
          ),
          in_line(
            2,
            step("fills too", "Part", At(OwnRow), [Set(put("up", number(1L)))]),
          ),
        ],
      },
    ],
    fingerprint: "crates",
  })
}

///|
/// The same, and a crate has two columns more. What is in them is his, though their type does not say so:
/// `said` is worked out from what is personal, and `echo` is written with that.
let talking : @plan.Program = {
  let stir = crates.asks[1]
  whole({
    ..crates,
    entities: crates.entities.map(e => {
      if e.name == "Crate" {
        {
          ..e,
          columns: [
            ..e.columns,
            column("said", Opt(words), Derived),
            column("echo", Opt(words), Kept(Ok(Null))),
          ],
        }
      } else {
        e
      }
    }),
    derived: [
      ..crates.derived,
      {
        entity: "Crate",
        column: "said",
        formula: Latest(
          value=Apply(OrErased, [
            cell(Line, "Part", "says", private_words),
            Lit(Text("nothing")),
          ]),
          by=cell(Line, "Part", "at", Int),
        ),
        source: "Part",
        by: Refers("crate"),
        where_: yes,
      },
    ],
    asks: crates.asks.map(a => {
      guard a.name == "Stir" else { return a }
      let echoes : @plan.StepPlan = {
        ..step("echoes", "Crate", stir.steps[0].host, []),
        // Before any other: it goes by what was there.
        turns: turns_at(0),
        arms: [
          {
            if_: When(same(cell(Event, "Stir", "cells", Int), number(1L))),
            then: Apply([
              Set(put("echo", cell(Host, "Crate", "said", Opt(words)))),
            ]),
          },
          { if_: Otherwise, then: Skip(Some("not told to")), },
        ],
      }
      { ..a, steps: [..a.steps, echoes], }
    }),
    fingerprint: "talking crates",
  })
}

///|
/// All rows there are, by entity and id.
async fn all_rows(bench : @trial.Bench) -> Map[@plan.RowKey, @plan.Cells] {
  let out : Map[@plan.RowKey, @plan.Cells] = Map([])
  for entity in bench.engine.env.program.entities {
    for row in bench.table(entity.name) {
      out[row.key] = row.cells
    }
  }
  out
}

///|
/// What lies between the two, a line for each row and each cell, but for the rules that did it. A row
/// that is new counts from what `in_the_beginning` says it was in the first moment.
fn between(
  before : Map[@plan.RowKey, @plan.Cells],
  after : Map[@plan.RowKey, @plan.Cells],
) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  let line = (row : @plan.RowKey, column : String, was, now) => {
    let hidden = column is ("word" | "pin" | "name" | "says" | "said" | "echo") &&
      row.entity != "Tag"
    out["\{row.entity} \{row.id} \{column}"] = if hidden {
      "hidden"
    } else {
      "\{@debug.to_string(was)} -> \{@debug.to_string(now)}"
    }
  }
  for row, cells in after {
    let was = match before.get(row) {
      Some(was) => was
      None => {
        out["\{row.entity} \{row.id}"] = "born"
        in_the_beginning(row.entity, cells)
      }
    }
    for column, now in cells {
      if was[column] != now {
        line(row, column, was[column], now)
      }
    }
  }
  for row, cells in before {
    if !after.contains(row) {
      out["\{row.entity} \{row.id}"] = "removed"
      for column, was in cells {
        line(row, column, was, @plan.Value::Null)
      }
    }
  }
  out
}

///|
/// As the declarations say it starts: what nobody gives when it is born.
fn in_the_beginning(entity : String, now : @plan.Cells) -> @plan.Cells {
  let cells = now.copy()
  match entity {
    "Part" => {
      cells["up"] = Int(0L)
      // Its rule gave it something, and he whose it is had been erased.
      if cells["says"] is Gone {
        cells["says"] = Null
      }
    }
    "Crate" => {
      cells["count"] = Int(0L)
      cells["sum"] = Int(0L)
      cells["last"] = Null
      if cells.contains("said") {
        cells["said"] = Null
      }
      if cells.contains("tags") {
        cells["tags"] = Int(0L)
        cells["tagged"] = Int(0L)
      }
    }
    "Tag" => {
      cells["n"] = Int(0L)
      cells["flag"] = Bool(false)
    }
    _ => ()
  }
  cells
}

///|
/// The same of the record; and by which rules.
fn on_record(
  all : Array[@code.ToldChange],
) -> (Map[String, String], Map[String, Array[String]]) raise {
  let out : Map[String, String] = Map([])
  let rules : Map[String, Array[String]] = Map([])
  let by = (at : String, all : Array[String]) => {
    let all = all.copy()
    all.sort()
    rules[at] = all
  }
  for c in all {
    let at = "\{c.row.entity} \{c.row.id}"
    match c.what {
      Born => out[at] = "born"
      Removed => out[at] = "removed"
      Changed => assert_eq(c.by, [])
    }
    if !(c.what is Changed) {
      by(at, c.by)
    }
    for cell in c.cells {
      let at = "\{at} \{cell.column}"
      assert_true(!out.contains(at))
      if cell.hidden {
        assert_eq((cell.was, cell.now), (Null, Null))
      }
      out[at] = if cell.hidden {
        "hidden"
      } else {
        "\{@debug.to_string(cell.was)} -> \{@debug.to_string(cell.now)}"
      }
      by(at, cell.by)
    }
  }
  (out, rules)
}

///|
/// Everything the one has and the other has not, or otherwise.
fn apart(
  wanted : Map[String, String],
  got : Map[String, String],
) -> Array[String] {
  let out = []
  for at, what in wanted {
    if got.get(at) != Some(what) {
      out.push(
        "\{at} is \{what}, and on record \{got.get(at).unwrap_or("not")}",
      )
    }
  }
  for at, what in got {
    if !wanted.contains(at) {
      out.push("\{at} is on record as \{what}, and is not so")
    }
  }
  out
}

///|
/// The rules that have done this, told from what was asked and what lies between.
fn done_by(
  name : String,
  told : (String) -> Int64,
  before : Map[@plan.RowKey, @plan.Cells],
  after : Map[@plan.RowKey, @plan.Cells],
  at : String,
) -> Array[String]? {
  let parts = at.split(" ").map(p => p.to_owned()).to_array()
  let entity = parts[0]
  let column = parts.get(2).unwrap_or("")
  let row : @plan.RowKey = { entity, id: parts[1], }
  let removed_by = (n : @plan.Value) => {
    let n = if n is Int(n) { n } else { 0L }
    // Where both would take it away, the other finds it gone.
    if n < told("n") {
      ["sheds"]
    } else if n > 1L {
      ["culls"]
    } else {
      []
    }
  }
  let out = match (name, entity, column) {
    // Two do the very same, and the second finds it done.
    ("Stir", "User", "shut") | ("Stir", "Crate", "state") =>
      if told("turn") == 2L {
        ["turns back"]
      } else {
        ["turns"]
      }
    ("Clear", _, _) => ["clears"]
    ("Leave", "User", "standing") => ["leaves"]
    // What was his went because he did.
    ("Leave", _, _) => return None
    // The first has made it, and the other has found it made.
    ("Do", "Tag", "" | "flag") | ("Do", "Crate", "tags") => ["tags"]
    ("Then", "Tag", "" | "flag") | ("Then", "Crate", "tags") => ["comes first"]
    ("Then", "Tag", "n") | ("Then", "Crate", "tagged") =>
      ["comes first", "comes after"]
    ("Do", "Tag", "n") if after[row]["name"] != Int(0L) => ["tags", "tags too"]
    ("Do", "Tag", "n") if told("n") == 0L =>
      ["tags", "tags too", "counts", "counts too"]
    ("Do", "Crate", "tagged") => ["tags", "tags too", "counts", "counts too"]
    // The one called nought.
    (_, "Tag", "" | "flag") | (_, "Crate", "tags") => ["counts"]
    (_, "Tag", _) | (_, "Crate", "tagged") => ["counts", "counts too"]
    ("Do", "Crate", "count") => ["packs"]
    ("Do", "Part", "") => ["packs"]
    ("Found", "Crate", "") => ["founds"]
    ("Found" | "Stir" | "Do", "Part", "up") if after.contains(row) =>
      ["fills", "fills too"]
    ("Found" | "Stir" | "Do", "Part", "says") if after.contains(row) =>
      ["erase"]
    ("Found", _, _) => ["first"]
    // They write the same: the one that comes after the other finds it done, and would have done it.
    (_, "Crate", "note") => {
      let first = if before[row]["note"] == Int(9L) {
        []
      } else {
        ["one", "two"].filter(rule => told(rule) == 1L)
      }
      if told("later") == 1L {
        [..first, "later"]
      } else {
        first
      }
    }
    // Each that has made it another, though it were by nothing in the end.
    (_, "Crate", "count" | "sum") => {
      let counts = (n : @plan.Value) => column == "count" || n != Int(0L)
      let out = []
      for key, cells in after {
        guard key.entity == "Part" && cells["crate"] == Text(row.id) else {
          continue
        }
        match before.get(key) {
          None => if counts(cells["n"]) { out.push("puts") }
          Some(was) =>
            if column == "sum" && was["n"] != cells["n"] {
              out.push("grows")
            }
        }
      }
      for key, cells in before {
        if key.entity == "Part" &&
          cells["crate"] == Text(row.id) &&
          !after.contains(key) &&
          counts(cells["n"]) {
          out.append(removed_by(cells["n"]))
        }
      }
      out
    }
    // Whichever of them put the last one there or took it away.
    (_, "Crate", "last" | "said") => return None
    (_, "Crate", "echo") => ["echoes"]
    (_, "Crate", "was_shut") => ["sees"]
    // It has given one who had been erased a word, and that is why there is none.
    (_, "Crate", "word") if after.get(row).bind(cells => cells.get(column))
      is Some(Gone) => ["cells", "erase"]
    (_, "Crate", _) => ["cells"]
    (_, _, "") if !before.contains(row) => ["puts"]
    (_, _, "n") if after.contains(row) => ["grows"]
    _ => removed_by(before[row]["n"])
  }
  let once : Array[String] = []
  for rule in out {
    if !once.contains(rule) {
      once.push(rule)
    }
  }
  once.sort()
  Some(once)
}

///|
fn stirring(
  who : String,
  crate : String,
  shut : Bool,
  any : (Int32) -> Int32,
  at : Int64,
) -> (Map[String, Int64], @run.Cause) {
  let told : Map[String, Int64] = Map::from_array([
    ("one", any(2).to_int64()),
    ("two", any(2).to_int64()),
    ("later", any(2).to_int64()),
    ("turn", if any(3) > 0 { 0L } else if shut { 2L } else { 1L }),
    ("cells", any(2).to_int64()),
    ("part", any(2).to_int64()),
    ("all", any(3).to_int64()),
    ("n", any(6).to_int64() - 1L),
    ("at", at),
  ])
  let one_of = (all : Array[@plan.Value]) => all[any(all.length())]
  let cells : Array[(String, @plan.Value)] = [
    ("crate", Text(crate)),
    ("label", one_of([Null, Text(""), Text("it's \"so\""), Text("x -> 1")])),
    ("flag", Bool(any(2) == 0)),
    (
      "data",
      one_of([Null, Text("[1]"), Text("{\"a\":9007199254740993}"), Text("null")]),
    ),
    ("price", one_of([Int(0L), Int(150L), Int(-5L), Int(999_999_999_999L)])),
    ("word", one_of([Null, Text("Vermilion"), Text("Quixotic")])),
    ("pin", one_of([Null, Text("kiwi-9"), Text("mango-7")])),
  ]
  for name, n in told {
    cells.push((name, Int(n)))
  }
  (told, asks_for("Stir", who~, cells))
}

///|
/// Dispatches made up at random, and after each one the record held against the rows. `quiet`: the
/// entities of which none is kept. In dispatch `leaves` ann goes, and what is hers.
async fn record_is_right(
  bench : @trial.Bench,
  quiet : Array[String],
  from : Int64,
  times : Int32,
  leaves : Int32,
  tagging~ : Bool = false,
) -> Map[String, Int32] {
  bench.seed([in_the_attic[0], in_the_attic[1]])
  let mut seed = from
  let any = (n : Int32) => {
    seed = (seed * 1103515245L + 12345L) & 0x7fffffffL
    ((seed >> 8) % n.to_int64()).to_int()
  }
  let seen : Map[String, Int32] = Map([])
  let mut before = all_rows(bench)
  for i in 0..<times {
    let crates = bench.table("Crate")
    let whom = if any(2) == 0 { "ann" } else { "bob" }
    let (name, told, cause) = if i == leaves {
      ("Leave", Map([]), asks_for("Leave", []))
    } else if crates.length() < 2 || any(8) == 0 {
      let n = any(4).to_int64()
      (
        "Found",
        Map([]),
        asks_for("Found", who="bob", [("whom", Text(whom)), ("n", Int(n))]),
      )
    } else {
      let one = crates[any(crates.length())]
      let crate = one.key.id
      let shut = one.cells["state"] == Text("Shut")
      let does = if tagging { any(3) } else { 2 }
      if crates.length() > 3 && any(6) == 0 {
        (
          "Clear",
          Map([]),
          asks_for("Clear", who="bob", [("crate", Text(crate))]),
        )
      } else if does < 2 {
        let name = if does == 0 { "Do" } else { "Then" }
        let n = any(5).to_int64()
        (
          name,
          Map([("n", n)]),
          asks_for(name, who="bob", [
            ("crate", Text(crate)),
            ("n", Int(n)),
            ("at", Int(i.to_int64() * 1000L + 1000L)),
          ]),
        )
      } else {
        let (told, cause) = stirring("bob", crate, shut, any, i.to_int64() + 1L)
        ("Stir", told, cause)
      }
    }
    let done = @engine.dispatch(bench.engine, cause) catch {
      @run.Stop::Refused(plan, ..) => fail("\{i}, \{name}: \{plan.code}")
      @run.Stop::Broken(why) => fail("\{i}, \{name}: \{why}")
      error => raise error
    }
    let after = all_rows(bench)
    let loud = (rows : Map[@plan.RowKey, @plan.Cells]) => {
      let out : Map[@plan.RowKey, @plan.Cells] = Map([])
      for row, cells in rows {
        if !quiet.contains(row.entity) {
          out[row] = cells
        }
      }
      out
    }
    let wanted = between(loud(before), loud(after))
    let (got, rules) = on_record(record_of(bench.engine, done))
    let wrong = apart(wanted, got)
    for at, by in rules {
      match done_by(name, n => told.get(n).unwrap_or(0L), before, after, at) {
        Some(those) =>
          if by != those {
            wrong.push(
              "\{at} by \{@debug.to_string(by)}, and it was \{@debug.to_string(those)}",
            )
          }
        None => if by.is_empty() { wrong.push("\{at} by nobody") }
      }
      // That there was something to be told of every kind.
      let kind = "\{at.split(" ").map(p => p.to_owned()).to_array().get(2).unwrap_or("")} \{wanted.get(at).unwrap_or("").length() > 0} \{by.length()}"
      seen[kind] = seen.get(kind).unwrap_or(0) + 1
      if tagging {
        let parts = at.split(" ").map(p => p.to_owned()).to_array()
        let what = "\{name} \{parts[0]} \{parts.get(2).unwrap_or(got[at])} \{by.length()}"
        seen[what] = seen.get(what).unwrap_or(0) + 1
      }
      if at.split(" ").count() == 2 {
        let what = got[at]
        seen[what] = seen.get(what).unwrap_or(0) + 1
      }
    }
    if wrong != [] {
      fail("\{i}, \{name} \{@debug.to_string(told)}: \{wrong.join("; ")}")
    }
    before = after
  }
  seen
}

///|
async test "after any dispatch, what is on record is what lies between the rows before and after it" {
  @trial.on_both("record_random", crates, Map([]), async fn(bench) {
    plainly(async fn() {
      let seen = record_is_right(bench, [], 20261226L, 160, 80)
      for
        what in [
          "born", "removed", "note true 1", "note true 2", "up true 2", "sum true 2",
          "last true 1", "word true 1", "pin true 1", "data true 1", "price true 1",
          "flag true 1", "label true 1", "name true 1", "standing true 1", "state true 1",
          " true 1", "was_shut true 1", "shut true 1",
        ] {
        assert_true(
          seen.contains(what),
          msg="\{what}: \{@debug.to_string(seen)}",
        )
      }
      nobodys_own(bench.engine)
    })
  })
}

///|
async test "what is taken out of personal data is not on record either, whatever type it has then" {
  @trial.on_both("record_taken_out", talking, Map([]), async fn(bench) {
    plainly(async fn() {
      let seen = record_is_right(bench, [], 3L, 60, 59)
      for what in ["said true 1", "echo true 1"] {
        assert_true(
          seen.contains(what),
          msg="\{what}: \{@debug.to_string(seen)}",
        )
      }
      nobodys_own(bench.engine)
    })
  })
}

///|
/// Goes through every table of the kernel, whatever it is called: no secret is in any, and what is
/// personal in none but the one that is made for it.
async fn nobodys_own(engine : @engine.Engine) -> Unit {
  let own = ["User", "Crate", "Part"]
  let kernel = besides(engine, own)
  let rest = besides(engine, [..own, "_Personal_"])
  assert_true(rest.contains("_Change_: ") && kernel.contains("_Personal_: "))
  assert_true(!rest.contains("_Personal_: "))
  says_none(kernel, ["kiwi-9", "mango-7"])
  says_none(rest, ["Vermilion", "Quixotic", "Zebedee", "Barnaby"])
}

///|
async test "of an entity that keeps none nothing is on record, and of the others all" {
  let program = { ..crates, unrecorded: ["Part"], fingerprint: "quiet", }
  @trial.on_both("record_quiet", program, Map([]), async fn(bench) {
    plainly(async fn() {
      ignore(record_is_right(bench, ["Part"], 7L, 40, 20))
      let there = bench.engine.env.driver.query(
        "SELECT DISTINCT \"entity\" FROM \{@names.kernel_table(Change)} ORDER BY 1",
        [],
      )
      assert_eq(there.map(r => r.get_at(0)), [
        Some(Text("Crate")),
        Some(Text("User")),
      ])
    })
  })
}

///|
/// How many statements this dispatch takes, those that only read too.
async fn statements(
  engine : @engine.Engine,
  faulty : Faulty,
  cause : @run.Cause,
) -> Int32 {
  let mut n = 0
  faulty.at = async fn(moment) { if moment is Before(_) { n += 1 } }
  ignore(@engine.dispatch(engine, cause))
  faulty.at = _ => ()
  n
}

///|
async test "as many statements for one row as for a hundred and fifty, and the record takes none more on PostgreSQL" {
  let took : Map[String, Array[Int32]] = Map([])
  for quiet in [false, true] {
    let program = if quiet {
      {
        ..crates,
        unrecorded: ["User", "Crate", "Part"],
        fingerprint: "all quiet",
      }
    } else {
      crates
    }
    on_each("record_statements", program, Map([]), async fn(engine, faulty) {
      let counts = []
      for n in [1, 20, 150] {
        let crate : @plan.RowKey = { entity: "Crate", id: "c\{n}", }
        @engine.seed(
          engine,
          crate,
          Map([
            ("owner", Text("bob")),
            ("note", Int(0L)),
            ("state", Text("Open")),
          ]),
        )
        for i in 0..<n {
          @engine.seed(
            engine,
            { entity: "Part", id: "p\{n}-\{i}", },
            Map([
              ("crate", Text(crate.id)),
              ("n", Int((i % 7).to_int64())),
              ("at", Int(i.to_int64())),
              ("says", Text("Quixotic")),
            ]),
          )
        }
        for all in [1L, 2L] {
          let cells : Array[(String, @plan.Value)] = [
            ("crate", Text(crate.id)),
            ("label", Text("l")),
            ("flag", Bool(true)),
            ("data", Null),
            ("price", Int(5L)),
            ("word", Null),
            ("pin", Text("kiwi-9")),
          ]
          for name in ["one", "two", "later", "cells", "part"] {
            cells.push((name, Int(1L)))
          }
          cells.append([
            ("all", Int(all)),
            ("n", Int(all * 3L)),
            ("at", Int(1L)),
            ("turn", Int(all)),
          ])
          counts.push(
            statements(engine, faulty, asks_for("Stir", who="bob", cells)),
          )
        }
      }
      let on = if engine.env.driver.dialect() is Postgres {
        "pg"
      } else {
        "lite"
      }
      took["\{on} \{quiet}"] = counts
    })
  }
  // Of the parts some are changed and the others only looked at, so they are held in different ways.
  for on, counts in took {
    @debug.assert_eq((on, counts), (on, Array::make(6, counts[0])))
  }
  // As many as without it. SQLite has no statement that writes into two tables, and takes as many more
  // for one row as for a hundred and fifty.
  assert_eq(took["pg false"], took["pg true"])
  let more = took["lite false"].mapi((i, n) => n - took["lite true"][i])
  assert_eq(more, Array::make(6, more[0]))
}

///|
/// A slip with JSON on it, which whoever marks the slip empties.
fn with_data(quiet : Bool) -> @plan.Program {
  let json : @plan.TypePlan = Opt(Json)
  let (asks_put, asks_mark) = (slips.asks[0], slips.asks[1])
  let marks = asks_mark.steps[0]
  whole({
    ..slips,
    entities: [
      user,
      { ..slip, columns: [..slip.columns, column("data", json, Mutable)], },
    ],
    asks: [
      { ..asks_put, items: [..asks_put.items, item("data", json)], },
      {
        ..asks_mark,
        steps: [
          {
            ..marks,
            arms: [
              {
                if_: Always,
                then: Apply([
                  Set(put("note", cell(Event, "Mark", "n", Int))),
                  Set(put("data", Lit(NoValue))),
                ]),
              },
            ],
          },
        ],
      },
    ],
    unrecorded: if quiet {
      ["Slip"]
    } else {
      []
    },
    fingerprint: "slips with data \{quiet}",
  })
}

///|
async test "told again, it is held against what it was born with, record or none, and JSON by what it says" {
  let codes : @code.Codes = Map::from_array([
    (
      Decide("PutDown"),
      @code.Code::Decide(async fn(_, told) {
        [
          Append(
            entity="Slip",
            id=None,
            cells([
              ("name", told["name"]),
              ("due", Int(0L)),
              ("told", told["at"]),
              ("code", Text("c")),
              ("note", Int(0L)),
              ("state", Text("New")),
              ("data", told["data"]),
            ]),
          ),
        ]
      }),
    ),
  ])
  for quiet in [false, true] {
    on_each("replay_data", with_data(quiet), codes, async fn(engine, _) {
      let says = (data : String) => {
        let ask = putting("s", 0L)
        if ask is Asked(cells=given, ..) {
          given["data"] = Text(data)
        }
        ask
      }
      let first = @engine.dispatch(
        engine,
        says("{\"a\":[1,2],\"b\":9007199254740993}"),
      )
      guard first.result is Some((row, _)) else { fail("there is a slip") }
      ignore(@engine.dispatch(engine, marking(row, 5L)))
      assert_eq(rows(engine, "Slip")[0].cells["data"], Null)
      // Whatever it says it in, and though none of it is there any more.
      let again = @engine.dispatch(
        engine,
        says("{ \"b\": 9007199254740993, \"a\": [1.0, 2] }"),
      )
      assert_eq(again.result.map(r => r.0), Some(row))
      assert_eq(again.event, None)
      for
        other in [
          "{\"a\":[1,2],\"b\":9007199254740992}", "{\"a\":[2,1],\"b\":9007199254740993}",
          "null",
        ] {
        assert_eq(
          ends(() => ignore(@engine.dispatch(engine, says(other)))),
          "another_one",
        )
      }
      assert_eq(count(engine, "Slip"), 1)
      let on_record = engine.env.driver.query(
        "SELECT 1 FROM \{@names.kernel_table(Change)} WHERE \"entity\" = 'Slip'",
        [],
      )
      assert_eq(on_record.is_empty(), quiet)
    })
  }
}

///|
/// The same rules, listed the other way round.
fn turned_round(program : @plan.Program) -> @plan.Program {
  let round = (steps : Array[@plan.StepPlan]) => {
    let out = steps.copy()
    out.rev_in_place()
    out
  }
  whole({
    ..program,
    asks: program.asks.map(a => { ..a, steps: round(a.steps), }),
    wires: program.wires.map(w => { ..w, steps: round(w.steps), }),
  })
}

///|
/// What is on record of a dispatch, a line for each thing. The id of a row that was there before is told.
async fn lines_of(
  bench : @trial.Bench,
  cause : @run.Cause,
  there : Array[String],
) -> Array[String] {
  let (what, rules) = on_record(
    record_of(bench.engine, @engine.dispatch(bench.engine, cause)),
  )
  let out = []
  for at, what in what {
    let parts = at.split(" ").map(p => p.to_owned()).to_array()
    if !there.contains(parts[1]) {
      parts[1] = "new"
    }
    out.push("\{parts.join(" ")}: \{what} by \{rules[at].join(", ")}")
  }
  out.sort()
  out
}

///|
async test "whichever of the rules is listed first, the record says the same" {
  let said : Array[Array[String]] = []
  for program in [crates, turned_round(crates)] {
    @trial.on_both("record_order", program, Map([]), async fn(bench) {
      plainly(async fn() {
        bench.seed([in_the_attic[0], in_the_attic[1]])
        let out = []
        let mut seed = 11L
        let any = (n : Int32) => {
          seed = (seed * 1103515245L + 12345L) & 0x7fffffffL
          ((seed >> 8) % n.to_int64()).to_int()
        }
        for i in 0..<40 {
          let crate = "c\{i}"
          let shut = any(2) == 0
          bench.seed([
            (
              "Crate",
              crate,
              Map([
                ("owner", Text("bob")),
                ("note", Int(0L)),
                ("state", Text(if shut { "Shut" } else { "Open" })),
              ]),
            ),
          ])
          let there = [crate, "ann", "bob"]
          for j in 0..<any(6) {
            there.push("p\{i}-\{j}")
            bench.seed([
              (
                "Part",
                "p\{i}-\{j}",
                Map([
                  ("crate", Text(crate)),
                  ("n", Int(any(4).to_int64())),
                  ("at", Int(j.to_int64())),
                  ("says", Text("Quixotic")),
                ]),
              ),
            ])
          }
          let (_, stir) = stirring("bob", crate, shut, any, 9L)
          out.append(lines_of(bench, stir, there))
          out.append(
            lines_of(
              bench,
              asks_for("Clear", who="bob", [("crate", Text(crate))]),
              there,
            ),
          )
        }
        said.push(out)
      })
    })
  }
  for i in 2..<said.length() {
    assert_eq(said[i], said[i - 2])
  }
  assert_true(said[0].iter().any(l => l.has_suffix("by culls, sheds")))
}

///|
async test "what is last is by the one that has made it another, and what has grown less by both" {
  // Each takes one of the last two away, and both say 7: after the first the last still says so.
  let takes = (name : String, at : Int64) => {
    step(
      name,
      "Part",
      Each({
        within: "crate",
        anchor: "Crate",
        of: cell(Event, "Clear", "crate", Id("Crate")),
        missing: Some(refusal("not_found")),
        if_none: None,
        where_: same(cell(Line, "Part", "at", Int), number(at)),
        order: Unsaid,
        order_from: None,
        take: None,
        with_new: None,
        shut: Unsaid,
      }),
      [Remove],
    )
  }
  let program = {
    ..crates,
    asks: crates.asks.map(a => {
      if a.name == "Clear" {
        {
          ..a,
          steps: [stands(takes("third", 3L), 1), stands(takes("second", 2L), 2)],
        }
      } else {
        a
      }
    }),
    fingerprint: "takes two",
  }
  for program in [whole(program), turned_round(program)] {
    @trial.on_both("record_together", program, Map([]), async fn(bench) {
      plainly(async fn() {
        bench.seed([
          in_the_attic[1],
          (
            "Crate",
            "c",
            Map([
              ("owner", Text("bob")),
              ("note", Int(0L)),
              ("state", Text("Open")),
            ]),
          ),
        ])
        for one in [(1L, 5L), (2L, 7L), (3L, 7L)] {
          bench.seed([
            (
              "Part",
              "p\{one.0}",
              Map([
                ("crate", Text("c")),
                ("n", Int(one.1)),
                ("at", Int(one.0)),
                ("says", Text("Quixotic")),
              ]),
            ),
          ])
        }
        let lines = lines_of(
          bench,
          asks_for("Clear", who="bob", [("crate", Text("c"))]),
          ["c", "p1", "p2", "p3"],
        )
        assert_eq(
          lines.filter(l => l.has_prefix("Crate c ") || l.contains(" n:")),
          [
            "Part p3 n: Int(7) -> Null by third", "Part p2 n: Int(7) -> Null by second",
            "Crate c last: Int(7) -> Int(5) by second", "Crate c sum: Int(19) -> Int(5) by third, second",
            "Crate c count: Int(3) -> Int(1) by third, second",
          ],
        )
      })
    })
  }
}

///|
/// Whether somebody was erased is asked once for all the rows with something of his, and what is done with the
/// answer asks for no more: one who was erased takes as many statements as one who is there.
async test "whether somebody was erased is asked once of all the rows, and one who was takes no more statements" {
  on_each("erased_statements", crates, Map([]), async fn(engine, faulty) {
    let took = []
    for whom in ["bob", "ann"] {
      let crate : @plan.RowKey = { entity: "Crate", id: "c-\{whom}", }
      ignore(
        @engine.seed(
          engine,
          crate,
          Map([
            ("owner", Text(whom)),
            ("note", Int(0L)),
            ("state", Text("Open")),
          ]),
        ),
      )
      if whom == "ann" {
        ignore(@engine.dispatch(engine, asks_for("Leave", [])))
      }
      let (all, asks) = (Ref(0), Ref(0))
      faulty.at = async fn(moment) {
        if moment is Before(sql) {
          all.val += 1
          if sql.contains(@names.kernel_table(Erasing)) {
            asks.val += 1
          }
        }
      }
      let cells : Array[(String, @plan.Value)] = [
        ("crate", Text(crate.id)),
        ("label", Null),
        ("flag", Bool(true)),
        ("data", Null),
        ("price", Int(5L)),
        ("word", Text("Vermilion")),
        ("pin", Null),
        ("n", Int(3L)),
        ("at", Int(1L)),
      ]
      for name in ["one", "two", "later", "turn", "all"] {
        cells.push((name, Int(0L)))
      }
      cells.append([("cells", Int(1L)), ("part", Int(1L))])
      ignore(@engine.dispatch(engine, asks_for("Stir", who="bob", cells)))
      faulty.at = _ => ()
      took.push((all.val, asks.val))
    }
    assert_eq(took[0], took[1])
    // Once for the rows, and once for what he has said himself.
    assert_eq(took[0].1, 2)
  })
}
