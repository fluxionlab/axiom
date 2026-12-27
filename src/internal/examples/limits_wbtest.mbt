// Both sides of what each check lets through, and where one mistake is told only once.

///|
priv struct Plainly {
  unit : Unit
}

///|
fn entity_of(name : String, columns : (@m.Columns[Plainly]) -> Unit) -> @m.Part {
  @m.pen(@m.name(name), c => {
    columns(c)
    { unit: (), }
  })
  .entity()
  .part()
}

///|
/// An entity `X` with these columns, in a module of its own.
fn with_(columns : (@m.Columns[Plainly]) -> Unit) -> Array[@m.Module] {
  [@m.module_("m", [entity_of("X", columns)])]
}

///|
priv struct Worked[T] {
  up : @m.Field[Worked[T], @m.Id[Worked[T]], @m.Link]
  from : @m.Field[Worked[T], T, @m.Fixed]
  a : @m.Field[Worked[T], T, @m.Derived]
}

///|
/// An entity `X` with one column, computed from what is stored in the row above.
fn[T] computed(as_ : @m.Type[T], stored : @m.Type[T]) -> Array[@m.Module] {
  let name : @m.Name[Worked[T]] = @m.name("X")
  let row_pen : @m.Pen[Worked[T]] = @m.pen(name, c => {
    up: c.refers("up_id", name),
    from: c.col("from", stored),
    a: c.derived("a", as_),
  })
  let row : @m.Entity[Worked[T]] = row_pen.entity()
  [
    @m.module_("m", [row.part()], wires=w => {
      w.compute(row.f.a, @m.lookup(row.f.up.then(row.f.from)))
    }),
  ]
}

///|
fn opened(
  id : String,
  about : String,
  modules : Array[@m.Module],
  listed : Array[String],
) -> Example {
  { id, about, modules, refused: [], listed, }
}

///|
let words : @m.Type[String] = @m.text(least=0, most=9)

///|
fn personal_column(
  c : @m.Columns[Plainly],
) -> @m.Field[Plainly, @m.Personal[String], @m.Fixed] {
  c.held_by_itself(c.col("p", @m.personal(words)))
}

///|
let gone : Loose = { text: "gone", next: [], }

///|
let from_on : Loose = { text: "on", next: ["lost"], }

///|
fn half_a_pair() -> String {
  String::from_array([(0xD800).unsafe_to_char()])
}

///|
fn stored_as(told : String) -> String {
  "a value of it is stored as \{told}: write text that is seen, in one line and without control characters"
}

///|
/// Three entities one after another; the module has the middle one with `to` declared by `there`,
/// and whoever wrote the column has it in hand as one that never changes.
fn by_way_of(there : (@m.Columns[Plainly]) -> Unit) -> Array[@m.Module] {
  let last : @m.Name[LastStep] = @m.name("Last")
  let end_pen : @m.Pen[LastStep] = @m.pen(last, c => {
    boss: c.mutable("boss", @m.opt(@m.points_to(user_name, why="for now"))),
  })
  let end : @m.Entity[LastStep] = end_pen.entity()
  let middle_pen : @m.Pen[MiddleStep] = @m.pen(@m.name("Middle"), c => {
    to: c.refers("to", last),
  })
  let middle : @m.Entity[MiddleStep] = middle_pen.entity()
  let first = entity_of("First", c => {
    let start = c.refers("start", middle.name)
    ignore(
      c.shared_with(
        personal_column(c),
        start.then(middle.f.to).then(end.f.boss).written_once(),
      ),
    )
  })
  [@m.module_("m", [first, entity_of("Middle", there), end.part()])]
}

///|
priv struct LastStep {
  boss : @m.Field[LastStep, @m.Points[User]?, @m.Mutable]
}

///|
priv struct MiddleStep {
  to : @m.Field[MiddleStep, @m.Id[LastStep], @m.Link]
}

///|
/// What `by_way_of` is listed with: the way is told whole.
let by_way_listed : Array[String] = [
  "First.p text(0..9) personal of First(id) shared with User(start.to.boss)", "Last.boss points? -> User, MUTABLE because \"for now\"",
  "First: NEVER ERASED by a state   [no state of it erases him: that takes a call to erase]",
]

///|
let limits : Array[Example] = [
  // ---- names
  opened(
    "name_63",
    "a name of 63 letters, and names of one",
    with_(c => {
      ignore(c.col("n".repeat(63), @m.int))
      ignore(c.col("a", @m.int))
    }),
    [],
  ),
  refused(
    "entity_capitals",
    "two entities whose names differ in capitals",
    [@m.module_("m", [entity_of("bookinG", _ => ())])],
    ["C2 bookinG: two entities have this name, capitals aside: rename one"],
  ),
  refused(
    "unlisted_twice",
    "an entity in no module, used by two columns",
    with_(c => {
      let nowhere : @m.Name[Plainly] = @m.name("Nowhere")
      ignore(c.refers("a", nowhere))
      let b = c.refers("b", nowhere)
      ignore(c.shared_with(c.held_by(c.col("p", @m.personal(words)), b), b))
    }),
    [
      "C2 Nowhere: this entity is in no module, and is used by X.a, X.b, X.p: list its part in one",
    ],
  ),
  // ---- types
  opened(
    "decimal_18",
    "as many digits as are kept, all of them after the point too",
    with_(c => {
      ignore(c.col("a", @m.decimal(18, 18)))
      ignore(c.col("b", @m.decimal(1, 0)))
      ignore(c.col("c", @m.vector(1)))
    }),
    [],
  ),
  refused(
    "decimal_19",
    "one digit more than is kept",
    with_(c => ignore(c.col("a", @m.decimal(19, 0)))),
    [
      "C2 X.a: decimal(19, 0) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
  ),
  opened(
    "one_text",
    "a text of exactly one character",
    with_(c => {
      ignore(c.col("a", @m.not_personal(@m.text(least=1, most=1), why="w")))
    }),
    ["X.a text(1..1) not personal (\"w\")"],
  ),
  refused(
    "kept_no_text",
    "a value for a column that takes none is told once",
    with_(c => {
      ignore(
        c.kept(
          "a",
          @m.not_personal(@m.text(least=5, most=2), why="w"),
          starts="abc",
        ),
      )
    }),
    [
      "C2 X.a: no text has at least 5 and at most 2 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    ],
  ),
  refused(
    "kept_scale",
    "born with a number that has fewer digits after the point",
    with_(c => {
      ignore(c.kept("a", @m.decimal(5, 2), starts=@m.units(1L, scale=0)))
    }),
    [
      "C2 X.a: starts= is a value the column does not take: it takes a number of 5 digits, 2 of them after the point",
    ],
  ),
  refused(
    "choice_text",
    "choices whose text is not seen as it is",
    with_(c => {
      let texts = ["", " ", "x\u{0}", "a\nb", half_a_pair(), "fine"]
      ignore(c.col("a", @m.one_of(texts.map(text => { text, next: [], }))))
    }),
    [
      "C2 X.a: " + stored_as("\"\""),
      "C2 X.a: " + stored_as("\" \""),
      "C2 X.a: " + stored_as("\"x\\u{0}\""),
      "C2 X.a: " + stored_as("\"a\\nb\""),
      "C2 X.a: " + stored_as("\"\\u{d800}\""),
    ],
  ),
  refused(
    "state_text",
    "the same of states, each told once",
    with_(c => {
      let next : Loose = { text: "a\nb", next: [], }
      let first : Loose = { text: "", next: ["a\nb"], }
      ignore(c.state("a", all=[first, next], born=[first]))
    }),
    ["C2 X.a: " + stored_as("\"\""), "C2 X.a: " + stored_as("\"a\\nb\"")],
  ),
  // ---- states
  refused(
    "no_states",
    "a column of no states has none to begin with, and that is all",
    with_(c => ignore(c.state("a", all=([] : Array[Loose]), born=[]))),
    ["C1 X.a: there is no state to be born in: name at least one in born="],
  ),
  refused(
    "one_forgotten",
    "a state in the middle that all= forgets is all that is told",
    with_(c => {
      ignore(personal_column(c))
      let state = c.state("a", all=[from_on, gone], born=[from_on])
      ignore(c.erases(state, on=[gone]))
    }),
    ["C1 X.a: it can come to state lost, which all= does not list"],
  ),
  refused(
    "two_forgotten",
    "a state that all= forgets, and the last one behind it",
    with_(c => {
      ignore(personal_column(c))
      let state = c.state("a", all=[from_on], born=[from_on])
      ignore(c.erases(state, on=[gone]))
    }),
    ["C1 X.a: it can come to state lost, which all= does not list"],
  ),
  refused(
    "erases_unreached",
    "erases on a state that is listed and that nothing leads to",
    with_(c => {
      ignore(personal_column(c))
      let state = c.state("a", all=[off, gone], born=[off])
      ignore(c.erases(state, on=[gone]))
    }),
    ["C1 X.a: nothing leads to state gone"],
  ),
  refused(
    "erases_unheld",
    "who forgets held_by is not told too that nothing is held",
    with_(c => {
      ignore(c.col("p", @m.personal(words)))
      ignore(c.erases(c.state("a", all=[off], born=[off]), on=[off]))
    }),
    [
      "C18 X.p: is personal: say whose it is (held_by), or erasing will not find it",
    ],
  ),
  refused(
    "erases_shared_only",
    "what one may only see is not held by one",
    [
      @m.module_("m", [
        entity_of("X", c => {
          ignore(c.erases(c.state("a", all=[off], born=[off]), on=[off]))
        }),
        entity_of("Y", c => {
          let x = c.refers("x", (@m.name("X") : @m.Name[Plainly]))
          ignore(c.shared_with(personal_column(c), x))
        }),
      ]),
    ],
    ["C18 X.a: erases a X, and nothing personal is held by one"],
  ),
  opened(
    "erases_by_two",
    "two columns whose states erase are both told",
    with_(c => {
      ignore(personal_column(c))
      for name in ["a", "b"] {
        ignore(c.erases(c.state(name, all=[on, off], born=[on]), on=[off]))
      }
    }),
    [
      "X.a state on|off erases on off", "X.b state on|off erases on off", "X.p text(0..9) personal of X(id)",
      "X: a = off, b = off",
    ],
  ),
  // ---- the last characters
  refused(
    "tail_0",
    "none of the characters",
    with_(c => ignore(c.tail("t", of=personal_column(c), keep=0))),
    ["C2 X.t: a tail column keeps 1 to 4 characters"],
  ),
  refused(
    "tail_5",
    "five of them",
    with_(c => ignore(c.tail("t", of=personal_column(c), keep=5))),
    ["C2 X.t: a tail column keeps 1 to 4 characters"],
  ),
  refused(
    "tail_of_tail",
    "the last characters of the last characters",
    with_(c => {
      let first = c.tail("t", of=personal_column(c), keep=4)
      ignore(c.tail("u", of=first, keep=2))
    }),
    [
      "C2 X.u: is the last characters of t, which is only the last characters of p: write of= the column p itself",
    ],
  ),
  refused(
    "tail_held_twice",
    "whose the last characters are, said twice again",
    with_(c => {
      let tail = c.tail("t", of=personal_column(c), keep=4)
      ignore(c.held_by_itself(c.held_by_itself(tail)))
    }),
    [
      "C18 X.t: is his whose p is, and is erased with it: take held_by away here",
    ],
  ),
  opened(
    "tails",
    "one and four characters, of a secret, and of a text that may be absent",
    with_(c => {
      let user = c.caller("by", user_name)
      let to = c.refers("to", user_name)
      let code = c.col("code", @m.personal(@m.secret(words)))
      ignore(c.tail("one", of=c.shared_with(c.held_by(code, user), to), keep=1))
      let maybe = c.held_by(c.col("maybe", @m.personal(@m.opt(words))), user)
      ignore(c.tail_opt("four", of=maybe, keep=4))
    }),
    [
      "X.by id -> User, stamped: who is calling", "X.code secret text(0..9) personal of User(by) shared with User(to)",
      "X.four text(0..4)? personal = last 4 of maybe of User(by)", "X.maybe text(0..9)? personal of User(by)",
      "X.one text(0..1) personal = last 1 of code of User(by) shared with User(to)",
    ],
  ),
  // ---- whose the data are
  refused(
    "shared_only",
    "whoever may see it too does not hold it",
    with_(c => {
      let by = c.caller("by", user_name)
      ignore(c.shared_with(c.col("p", @m.personal(words)), by))
    }),
    [
      "C18 X.p: is personal: say whose it is (held_by), or erasing will not find it",
    ],
  ),
  opened(
    "held_by_way",
    "a caller who may be absent holds it, and the reader is warned",
    with_(c => {
      let by = c.may_caller("by", user_name)
      ignore(c.held_by(c.col("p", @m.personal(words)), by.present()))
    }),
    [
      "X.by id? -> User, stamped: who is calling", "X.p text(0..9) personal of User(by)   [rows that point at nobody are out of reach of erasing]",
    ],
  ),
  opened(
    "held_past_absent",
    "the same where a step on the way may be absent",
    [
      @m.module_("m", [
        entity_of("X", c => {
          let slot_ = c.refers_opt("slot", slot.name)
          ignore(
            c.held_by(
              c.col("p", @m.personal(words)),
              slot_.maybe_then(slot.f.owner).present(),
            ),
          )
        }),
      ]),
    ],
    [
      "X.p text(0..9) personal of User(slot.owner)   [rows that point at nobody are out of reach of erasing]",
    ],
  ),
  opened(
    "shared_by_way",
    "written once at the end of a way none of which changes",
    by_way_of(c => ignore(c.refers("to", (@m.name("Last") : @m.Name[LastStep])))),
    by_way_listed,
  ),
  refused(
    "shared_by_way_mutable",
    "a step before the last that changes in the module",
    by_way_of(c => {
      ignore(
        c.mutable(
          "to",
          @m.points_to((@m.name("Last") : @m.Name[LastStep]), why="moves"),
        ),
      )
    }),
    [
      "C2 First.p: Middle.to is not as declared in its module: the type, the marks or the owner differ",
    ],
  ),
  refused(
    "shared_by_way_kept",
    "the same, absent at birth",
    by_way_of(c => {
      ignore(
        c.kept(
          "to",
          @m.opt(
            @m.points_to((@m.name("Last") : @m.Name[LastStep]), why="moves"),
          ),
          starts=None,
        ),
      )
    }),
    [
      "C2 First.p: Middle.to is not as declared in its module: the type, the marks or the owner differ",
    ],
  ),
  refused(
    "shared_by_way_derived",
    "the same, computed",
    by_way_of(c => {
      ignore(
        c.derived(
          "to",
          @m.points_to((@m.name("Last") : @m.Name[LastStep]), why="moves"),
        ),
      )
    }),
    [
      "C8 Middle.to: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
      "C2 First.p: Middle.to is not as declared in its module: the type, the marks or the owner differ",
    ],
  ),
  opened(
    "shared_kept",
    "written once, and declared as absent at birth",
    with_(c => {
      let to = c.kept(
        "to",
        @m.opt(@m.points_to(user_name, why="told once")),
        starts=None,
      )
      ignore(c.shared_with(personal_column(c), to.written_once()))
    }),
    [
      "X.p text(0..9) personal of X(id) shared with User(to)", "X.to points? -> User, MUTABLE because \"told once\"",
      "X: NEVER ERASED by a state   [no state of it erases him: that takes a call to erase]",
    ],
  ),
  refused(
    "shared_secret_kept",
    "a secret along one that is written once",
    with_(c => {
      let to = c.kept(
        "to",
        @m.opt(@m.points_to(user_name, why="told once")),
        starts=None,
      )
      let code = c.held_by_itself(c.col("p", @m.personal(@m.secret(words))))
      ignore(c.shared_with(code, to.written_once()))
    }),
    [
      "C18 X.p: is secret, so shared_with only takes a reference fixed at birth, and X.to may change",
    ],
  ),
  // ---- free text
  refused(
    "both_in_a_list",
    "personal, and what is in the list of it is not",
    with_(c => {
      let texts = @m.list(@m.not_personal(words, why="w"))
      ignore(c.held_by_itself(c.col("p", @m.personal(texts))))
    }),
    [
      "C41 X.p: is said to be personal and also not personal: keep one of personal and not_personal",
    ],
  ),
  opened(
    "unsaid",
    "everything that may hold free text, in one sentence",
    with_(c => {
      ignore(c.col("text", words))
      ignore(c.col("maybe", @m.opt(words)))
      ignore(c.col("secret", @m.secret(words)))
      ignore(c.col("list", @m.list(words)))
      ignore(c.col("json", @m.json))
      ignore(c.col("blob", @m.blob))
    }),
    [
      "X.secret secret text(0..9)   [has no owner: nobody can see it]", "== nobody has said whether it is personal",
      "X.text, X.maybe, X.secret, X.list, X.json, X.blob: free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
    ],
  ),
  opened(
    "derived_text",
    "computed text: what it is computed from says it",
    computed(words, @m.not_personal(words, why="w")),
    [
      "X.a text(0..9)", "X.from text(0..9) not personal (\"w\")", "== declared, and NOT TOLD HERE YET",
      "X.a: how a derived column is computed (compute)",
    ],
  ),
  // ---- reasons
  refused(
    "unseen_reasons",
    "reasons nothing of which is seen",
    with_(c => {
      ignore(c.col("a", @m.not_personal(words, why="\u{A0}\u{3000}")))
      ignore(c.mutable("b", @m.points_to(user_name, why="\u{200B}")))
      ignore(c.col("c", @m.list(@m.points_to(user_name, why="\u{0}"))))
    }),
    [
      "C37 X.b: points_to gives an empty reason: say why", "C37 X.c: points_to gives an empty reason: say why",
      "C37 X.a: not_personal gives an empty reason: say why",
    ],
  ),
  opened(
    "forged",
    "a reason and a choice that would write lines and marks of their own",
    with_(c => {
      ignore(
        c.col(
          "a",
          @m.not_personal(words, why="one\n== erased on\nX: a = \"b\"\u{202E}"),
        ),
      )
      ignore(
        c.col("b", @m.one_of([{ text: "x|y of User(id)", next: [], }, on])),
      )
    }),
    [
      "X.a text(0..9) not personal (\"one\\n== erased on\\nX: a = \\\"b\\\"\\u{202e}\")",
      "X.b one of \"x|y of User(id)\"|on",
    ],
  ),
  // ---- the listing
  opened(
    "references",
    "references with a reason, in a column that changes, in one that does not and in a list",
    with_(c => {
      ignore(c.col("a", @m.points_to(user_name, why="as it was")))
      ignore(
        c.col("b", @m.list(@m.opt(@m.points_to(user_name, why="who came")))),
      )
      ignore(c.mutable("c", @m.points_to(user_name, why="for now")))
    }),
    [
      "X.a points -> User, because \"as it was\"", "X.b list of points? -> User, because \"who came\"",
      "X.c points -> User, MUTABLE because \"for now\"",
    ],
  ),
  opened(
    "reference_computed",
    "a reference with a reason, in a column that is computed",
    computed(
      @m.points_to(user_name, why="who came last"),
      @m.points_to(user_name, why="as it was"),
    ),
    [
      "X.a points -> User, MUTABLE because \"who came last\"", "X.from points -> User, because \"as it was\"",
      "== declared, and NOT TOLD HERE YET", "X.a: how a derived column is computed (compute)",
    ],
  ),
  opened(
    "secrets_inside",
    "a list of secrets is as secret as they are",
    with_(c => {
      ignore(
        c.held_by_itself(
          c.col("a", @m.personal(@m.list(@m.opt(@m.secret(words))))),
        ),
      )
      ignore(c.col("b", @m.secret(@m.int)))
    }),
    [
      "X.a secret list of text(0..9)? personal of X(id)", "X.b secret int   [has no owner: nobody can see it]",
      "X: NEVER ERASED by a state   [no state of it erases him: that takes a call to erase]",
    ],
  ),
  opened(
    "not_told",
    "nothing is told of what only the declaration says",
    with_(c => {
      ignore(c.col("a", @m.int))
      ignore(c.mutable("b", @m.opt(@m.time)))
      ignore(c.kept("c", @m.bool, starts=true))
      ignore(c.refers("d", user_name))
      ignore(c.refers_opt("e", user_name))
    }),
    [],
  ),
]

///|
/// What stands at the head of the listing of these modules alone.
fn head(modules : Array[@m.Module]) -> Array[String] {
  @app.listing(modules)
  .split("\n")
  .map(line => line.to_owned())
  .take_while(line => line != "== columns" && line != "")
  .collect()
}

///|
let left_out = "Only what follows from the declarations and who is given what is told here. Not told are columns and references that nothing follows from, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that."

///|
test "the head explains what the listing tells of, whatever words an author uses" {
  assert_eq(head([]), [])
  assert_eq(head(with_(c => ignore(c.col("a", @m.int)))), [
    "== how to read this", left_out,
  ])
  // The words of the kernel, said by an author.
  let forged = with_(c => {
    ignore(
      c.derived(
        "secret",
        @m.points_to(
          (@m.name("X") : @m.Name[Plainly]),
          why="personal, on_record secret shared with [a] not personal (b)",
        ),
      ),
    )
  })
  assert_eq(head(forged), ["== how to read this", left_out])
}

///|
test "a secret somebody else may see is not said to be for its owner only" {
  let secret = (share : Bool) => {
    with_(c => {
      let code = c.held_by_itself(c.col("p", @m.personal(@m.secret(words))))
      let to = c.refers("to", (@m.name("X") : @m.Name[Plainly]))
      if share {
        ignore(c.shared_with(code, to))
      }
      // Another one, for its owner only.
      ignore(c.held_by_itself(c.col("q", @m.personal(@m.secret(words)))))
    })
  }
  let about = (share : Bool) => {
    head(secret(share)).filter(line => line.has_prefix("secret"))
  }
  assert_eq(about(false), ["secret: handed to its owner only."])
  assert_eq(about(true), [
    "secret: handed only to its owner and to those it is shared with.",
  ])
}

///|
test "the lines go by their letters, not by their length" {
  let names = ["b", "aaa", "ab", "B"]
  let modules = [
    @m.module_(
      "m",
      names.map(name => {
        entity_of(name + "_", c => ignore(c.caller("by", user_name)))
      }),
    ),
  ]
  let lines = without_help(@app.listing(modules))
    .filter(line => line.contains(".by"))
    .map(line => line[:line.find(".").unwrap()].to_owned())
  assert_eq(lines, ["B_", "aaa_", "ab_", "b_"])
}

///|
test "a name cannot break a line, in a refusal or in the listing" {
  let modules = with_(c => {
    ignore(c.caller("a\n== b", (@m.name("X") : @m.Name[Plainly])))
  })
  assert_eq(@app.check_all(modules).map(f => "\{f}"), [
    "C2 X.a\\n== b: will not do as a name: letters, digits and _ only, a letter first",
  ])
  assert_true(
    @app.listing(modules).contains(
      "\nX.a\\n== b id -> X, stamped: who is calling\n",
    ),
  )
}

///|
test "what is declared cannot be added to afterwards" {
  let mut kept : @m.Columns[Plainly]? = None
  let choices = [on, off]
  let x = entity_of("X", c => {
    kept = Some(c)
    ignore(c.col("a", @m.one_of(choices)))
  })
  let modules = [@m.module_("m", [x])]
  let before = @app.listing(modules)
  guard kept is Some(c) else { fail("no columns") }
  ignore(c.col("later", words))
  choices.push(gone)
  assert_eq(@app.check_all(modules).length(), 0)
  assert_eq(@app.listing(modules), before)
}
