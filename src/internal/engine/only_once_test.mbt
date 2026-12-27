// Two rules may do the same, and it is done only once: nothing says which of them is first, for it comes to
// the same. Then the record says of both that they did it, whichever is listed first.

///|
/// A crate and what is in it, and `Do`, which does `steps` to it, and `Then`, which does `then`. A tag is one of its crate and name; a
/// `Pass` is so as long as it is open.
fn does_to_a_crate(
  steps : Array[@plan.StepPlan],
  then~ : Array[@plan.StepPlan] = [],
  wires~ : Array[@plan.WirePlan] = [],
) -> @plan.Program {
  let tag = (name : String) => @plan.EntityPlan::{
    name,
    columns: [
      column("crate", Id("Crate"), Link),
      column("name", Int, Fixed),
      column("n", Int, Kept(Ok(Int(0L)))),
      column("flag", Bool, Kept(Ok(Bool(false)))),
      state("state", ["Open", "Shut"], ["Open"], [("Open", ["Shut"])]),
    ],
    projects: None,
  }
  let key = (while_ : (String, Array[String])?) => @plan.KeyPlan::{
    columns: ["crate", "name"],
    while_,
    or_refuse: refusal("taken"),
    replays: false,
    gives_back: [],
    pair: false,
    itself: None,
  }
  let clear = crates.asks[2]
  let does = (name : String, steps : Array[@plan.StepPlan]) => {
    ..clear,
    name,
    steps,
    items: [..clear.items, item("n", Int), item("at", Int)],
  }
  whole({
    ..crates,
    entities: [
      ..crates.entities.map(e => {
        if e.name == "Crate" {
          {
            ..e,
            columns: [
              ..e.columns,
              column("tags", Int, Derived),
              column("tagged", Int, Derived),
            ],
          }
        } else {
          e
        }
      }),
      tag("Tag"),
      tag("Pass"),
    ],
    limits: [
      ..crates.limits,
      limits("Tag", keys=[key(None)], on_remove=Map([("crate", RemoveToo)])),
      limits(
        "Pass",
        keys=[key(Some(("state", ["Open"])))],
        on_remove=Map([("crate", RemoveToo)]),
      ),
    ],
    derived: [
      ..crates.derived,
      {
        entity: "Crate",
        column: "tags",
        formula: Count,
        source: "Tag",
        by: Refers("crate"),
        where_: yes,
      },
      {
        entity: "Crate",
        column: "tagged",
        formula: Sum(cell(Line, "Tag", "n", Int)),
        source: "Tag",
        by: Refers("crate"),
        where_: yes,
      },
    ],
    asks: [..crates.asks, does("Do", steps), does("Then", then)],
    wires: [..crates.wires, ..wires],
    fingerprint: "does to a crate",
  })
}

///|
let done_to : @plan.HostPlan = At(
  ById(
    cell(Event, "Do", "crate", Id("Crate")),
    missing=Some(Refuse(refusal("not_found", status=404))),
  ),
)

///|
/// The same, where it is nothing to the rule that somebody has taken the crate away before.
let done_to_if_there : @plan.HostPlan = At(
  ById(
    cell(Event, "Do", "crate", Id("Crate")),
    missing=Some(Skip(Some("it is gone"))),
  ),
)

///|
/// Takes the tag of this name, or makes it.
fn tags(
  name : String,
  effects : Array[@plan.EffectPlan],
  crate~ : @plan.Ast = cell(Event, "Do", "crate", Id("Crate")),
  called~ : @plan.Ast = number(1L),
  line~ : Int32? = None,
) -> @plan.StepPlan {
  {
    ..step(
      name,
      "Tag",
      At(
        OrBorn(key=0, [put("crate", crate), put("name", called)], rest=[
          put("state", Lit(Choice("Open"))),
        ]),
      ),
      effects,
    ),
    line: line.map(place => { place, by: [], }),
  }
}

///|
let n_and_one : @plan.EffectPlan = Set(
  put("n", plus(cell(Host, "Tag", "n", Int), number(1L))),
)

///|
let shuts : @plan.EffectPlan = Moves(
  column="state",
  from=["Open"],
  to="Shut",
  or_refuse=Some(refusal("stands")),
)

///|
/// What is on record of `Do`, on both databases and with the rules listed either way; it says the same.
async fn told_of(
  program : @plan.Program,
  there~ : Array[(String, String, @plan.Cells)] = [],
) -> Array[String] {
  let said : Array[Array[String]] = []
  for program in [program, turned_round(program)] {
    @trial.on_both("record_once", program, Map([]), async fn(bench) {
      plainly(async fn() {
        bench.seed(
          [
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
            ..there,
          ],
        )
        let cause = asks_for("Do", who="bob", [
          ("crate", Text("c")),
          ("n", Int(1L)),
          ("at", Int(0L)),
        ])
        let known = ["bob", "c", ..there.map(r => r.1)]
        said.push(
          lines_of(bench, cause, known) catch {
            @run.Stop::Refused(plan, ..) => ["refused: \{plan.code}"]
            @run.Stop::Broken(why) => ["broken: \{why}"]
            error => raise error
          },
        )
      })
    })
  }
  for one in said {
    assert_eq(one, said[0])
  }
  said[0]
}

///|
fn those_of(lines : Array[String], of : Array[String]) -> Array[String] {
  lines.filter(l => of.iter().any(o => l.has_prefix(o)))
}

///|
let a_tag : (String, String, @plan.Cells) = (
  "Tag",
  "t",
  Map([
    ("crate", Text("c")),
    ("name", Int(1L)),
    ("state", Text("Open")),
    ("n", Int(3L)),
  ]),
)

///|
async test "a cell that two rules make the same, or both add to, is by both" {
  let sets = (name : String) => {
    step(name, "Crate", done_to, [Set(put("note", number(9L)))])
  }
  inspect(
    told_of(does_to_a_crate([sets("a"), sets("b"), sets("c")])).join("\n"),
    content=(
      #|Crate c note: Int(0) -> Int(9) by a, b, c
    ),
  )
  // All the same whether it is a rule or a cause more.
  let adds = (name : String) => tags(name, [n_and_one])
  inspect(
    told_of(does_to_a_crate([adds("a"), adds("b")]), there=[a_tag]).join("\n"),
    content=(
      #|Tag t n: Int(3) -> Int(5) by a, b
      #|Crate c tagged: Int(3) -> Int(5) by a, b
    ),
  )
}

///|
/// Two parts at once, later than all there are.
let packs : @plan.StepPlan = {
  let part = (at : Int64) => {
    @plan.EffectPlan::Born(entity="Part", [
      put("crate", IdOf(Host)),
      put("n", number(0L)),
      put("at", plus(cell(Event, "Do", "at", Int), number(at))),
      put("says", Lit(Of(private_words, Text("Quixotic")))),
    ])
  }
  step("packs", "Crate", done_to, [part(1L), part(2L)])
}

///|
/// And what follows from each of the two.
fn two_parts(steps : Array[@plan.StepPlan]) -> @plan.Program {
  does_to_a_crate([packs], wires=[{ on: Born("Part"), steps, after: [], }])
}

///|
let crate_of_part : @plan.Ast = cell(Event, "Part", "crate", Id("Crate"))

///|
async test "what one rule does for two causes and another does too is by both" {
  let flags = (name : String) => {
    step(name, "Crate", At(ById(crate_of_part, missing=None)), [
      Set(put("flag", yes)),
    ])
  }
  inspect(
    those_of(told_of(two_parts([flags("a"), flags("b")])), ["Crate c flag"]).join(
      "\n",
    ),
    content=(
      #|Crate c flag: Bool(false) -> Bool(true) by a, b
    ),
  )
}

///|
async test "a row that two rules bring into one state, or take away, is so by both" {
  let does = (name : String, effect : @plan.EffectPlan) => {
    step(name, "Crate", done_to_if_there, [effect])
  }
  inspect(
    told_of(does_to_a_crate([does("a", shuts), does("b", shuts)])).join("\n"),
    content=(
      #|User bob shut: Int(0) -> Int(1) by a, b
      #|Crate c state: Text("Open") -> Text("Shut") by a, b
    ),
  )
  inspect(
    those_of(
      told_of(does_to_a_crate([does("a", Remove), does("b", Remove)]), there=[
        a_tag,
      ]),
      ["Tag t", "Crate c:", "Crate c tag"],
    ).join("\n"),
    content=(
      #|Tag t: removed by a, b
      #|Crate c: removed by a, b
      #|Tag t n: Int(3) -> Null by a, b
      #|Tag t name: Int(1) -> Null by a, b
      #|Crate c tags: Int(1) -> Null by a, b
      #|Crate c tagged: Int(3) -> Null by a, b
      #|Tag t crate: Text("c") -> Null by a, b
      #|Tag t flag: Bool(false) -> Null by a, b
      #|Tag t state: Text("Open") -> Null by a, b
    ),
  )
}

///|
async test "a row that two rules make or take by one key is made by both" {
  let makes = (name : String) => tags(name, [n_and_one])
  inspect(
    told_of(does_to_a_crate([makes("a"), makes("b")])).join("\n"),
    content=(
      #|Tag new: born by a, b
      #|Tag new n: Int(0) -> Int(2) by a, b
      #|Crate c tags: Int(0) -> Int(1) by a, b
      #|Crate c tagged: Int(0) -> Int(2) by a, b
    ),
  )
  inspect(
    told_of(does_to_a_crate([makes("a"), makes("b"), makes("c")])).join("\n"),
    content=(
      #|Tag new: born by a, b, c
      #|Tag new n: Int(0) -> Int(3) by a, b, c
      #|Crate c tags: Int(0) -> Int(1) by a, b, c
      #|Crate c tagged: Int(0) -> Int(3) by a, b, c
    ),
  )
  // Whatever else each does to the new row it does as the first, too.
  let marks = (name : String) => tags(name, [Set(put("flag", yes)), shuts])
  inspect(
    told_of(does_to_a_crate([marks("a"), marks("b")])).join("\n"),
    content=(
      #|Tag new: born by a, b
      #|Crate c tags: Int(0) -> Int(1) by a, b
      #|Tag new flag: Bool(false) -> Bool(true) by a, b
      #|Tag new state: Text("Open") -> Text("Shut") by a, b
    ),
  )
  // What it makes besides is its own.
  let gives = (name : String, name_of : Int64) => {
    tags(name, [
      n_and_one,
      Born(entity="Pass", [
        put("crate", cell(Host, "Tag", "crate", Id("Crate"))),
        put("name", number(name_of)),
        put("state", Lit(Choice("Open"))),
      ]),
    ])
  }
  inspect(
    told_of(does_to_a_crate([gives("a", 1L), gives("b", 2L)])).join("\n"),
    content=(
      #|Pass new: born by a
      #|Pass new: born by b
      #|Tag new: born by a, b
      #|Tag new n: Int(0) -> Int(2) by a, b
      #|Crate c tags: Int(0) -> Int(1) by a, b
      #|Crate c tagged: Int(0) -> Int(2) by a, b
    ),
  )
  // Each of the two, and for two causes each.
  let of_part = (name : String) => tags(name, [n_and_one], crate=crate_of_part)
  inspect(
    those_of(told_of(two_parts([of_part("a")])), ["Tag", "Crate c tag"]).join(
      "\n",
    ),
    content=(
      #|Tag new: born by a
      #|Tag new n: Int(0) -> Int(2) by a
      #|Crate c tags: Int(0) -> Int(1) by a
      #|Crate c tagged: Int(0) -> Int(2) by a
    ),
  )
  inspect(
    those_of(told_of(two_parts([of_part("a"), of_part("b")])), [
      "Tag", "Crate c tag",
    ]).join("\n"),
    content=(
      #|Tag new: born by a, b
      #|Tag new n: Int(0) -> Int(4) by a, b
      #|Crate c tags: Int(0) -> Int(1) by a, b
      #|Crate c tagged: Int(0) -> Int(4) by a, b
    ),
  )
}

///|
async test "where it is said which comes first, that one makes the row and the other finds it" {
  let makes = (name : String, line : Int32?) => {
    tags(name, [n_and_one, Set(put("flag", yes))], line~)
  }
  inspect(
    told_of(does_to_a_crate([makes("a", Some(1)), makes("b", Some(2))])).join(
      "\n",
    ),
    content=(
      #|Tag new: born by a
      #|Crate c tags: Int(0) -> Int(1) by a
      #|Tag new n: Int(0) -> Int(2) by a, b
      #|Crate c tagged: Int(0) -> Int(2) by a, b
      #|Tag new flag: Bool(false) -> Bool(true) by a
    ),
  )
  // `b` may come before `a` as well as after `c`; `c` comes after `a`.
  inspect(
    told_of(
      does_to_a_crate([
        makes("a", Some(1)),
        makes("b", None),
        makes("c", Some(2)),
      ]),
    ).join("\n"),
    content=(
      #|Tag new: born by a, b
      #|Crate c tags: Int(0) -> Int(1) by a, b
      #|Tag new n: Int(0) -> Int(3) by a, b, c
      #|Crate c tagged: Int(0) -> Int(3) by a, b, c
      #|Tag new flag: Bool(false) -> Bool(true) by a, b
    ),
  )
}

///|
async test "of a key that one gives up and another takes each has done its own" {
  let takes = step("takes", "Crate", done_to, [
    Born(entity="Pass", [
      put("crate", IdOf(Host)),
      put("name", number(1L)),
      put("state", Lit(Choice("Open"))),
    ]),
  ])
  let gives = step(
    "gives",
    "Pass",
    At(
      ByKey(
        key=0,
        [
          put("crate", cell(Event, "Do", "crate", Id("Crate"))),
          put("name", number(1L)),
        ],
        missing=Refuse(refusal("not_found", status=404)),
      ),
    ),
    [shuts],
  )
  inspect(
    told_of(does_to_a_crate([takes, gives]), there=[("Pass", "p", a_tag.2)]).join(
      "\n",
    ),
    content=(
      #|Pass new: born by takes
      #|Pass p state: Text("Open") -> Text("Shut") by gives
    ),
  )
  // Where both take it, the key says no, and there is nothing to be told.
  inspect(
    told_of(does_to_a_crate([takes, { ..takes, name: "takes too", }])).join(
      "\n",
    ),
    content=(
      #|refused: taken
    ),
  )
}

///|
/// Of two that nothing is said of, and of two of which one comes first, though it is listed last. The tag
/// called nought is made with the first part.
let tagging : @plan.Program = {
  let does = [n_and_one, Set(put("flag", yes))]
  let of = (ask : String, name : String, line : Int32?) => {
    tags(
      name,
      does,
      crate=cell(Event, ask, "crate", Id("Crate")),
      called=cell(Event, ask, "n", Int),
      line~,
    )
  }
  let of_part = (name : String) => {
    tags(name, does, crate=crate_of_part, called=number(0L))
  }
  does_to_a_crate(
    [packs, of("Do", "tags", None), of("Do", "tags too", None)],
    then=[
      of("Then", "comes after", Some(2)),
      of("Then", "comes first", Some(1)),
    ],
    wires=[
      {
        on: Born("Part"),
        steps: [of_part("counts"), of_part("counts too")],
        after: [],
      },
    ],
  )
}

///|
async test "after any dispatch, whoever might have made a tag is on record for it, however they are listed" {
  for program in [tagging, turned_round(tagging)] {
    @trial.on_both("record_tags", program, Map([]), async fn(bench) {
      plainly(async fn() {
        let seen = record_is_right(bench, [], 7L, 120, 119, tagging=true)
        for
          what in [
            "Do Tag born 2", "Then Tag born 1", "Found Tag born 2", "Do Tag n 2",
            "Do Tag n 4", "Then Tag n 2", "Do Crate tags 2", "Then Crate tags 1",
            "Do Crate tagged 4", "Then Tag flag 1", "Do Tag flag 2",
          ] {
          assert_true(
            seen.contains(what),
            msg="\{what}: \{@debug.to_string(seen)}",
          )
        }
      })
    })
  }
}

///|
/// Of the last two rows, that say the same, each is taken away by another rule: neither alone has changed
/// what is said last, and both together have, and so what is computed from that.
async test "what is computed from what only all together have changed is by all of them" {
  let takes = (name : String, at : Int64) => {
    step(
      name,
      "Part",
      Each({
        within: "crate",
        anchor: "Crate",
        of: cell(Event, "Do", "crate", Id("Crate")),
        missing: Some(refusal("not_found", status=404)),
        if_none: None,
        where_: same(cell(Line, "Part", "at", Int), number(at)),
        order: Unsaid,
        take: None,
        with_new: None,
        shut: Unsaid,
      }),
      [Remove],
    )
  }
  let program = does_to_a_crate([takes("a", 3L), takes("b", 2L)])
  let program = whole({
    ..program,
    entities: program.entities.map(e => {
      if e.name == "User" {
        { ..e, columns: [..e.columns, column("top", Opt(Int), Derived)], }
      } else {
        e
      }
    }),
    derived: [
      ..program.derived,
      {
        entity: "User",
        column: "top",
        formula: Latest(
          value=cell(Line, "Crate", "last", Opt(Int)),
          by=cell(Line, "Crate", "note", Int),
        ),
        source: "Crate",
        by: Refers("owner"),
        where_: yes,
      },
    ],
  })
  let part = (at : Int64, n : Int64) => {
    (
      "Part",
      "p\{at}",
      (
        {
          "crate": Text("c"),
          "n": Int(n),
          "at": Int(at),
          "says": Text("Quixotic"),
        } : @plan.Cells),
    )
  }
  inspect(
    those_of(
      told_of(program, there=[part(1L, 7L), part(2L, 5L), part(3L, 5L)]),
      ["Crate c last", "User bob top"],
    ).join("\n"),
    content=(
      #|Crate c last: Int(5) -> Int(7) by a, b
      #|User bob top: Int(5) -> Int(7) by a, b
    ),
  )
}
