// Somebody who has left his number and has no account. Later he may turn out to be one of the mates, and when he leaves
// them the number goes with him: the caller-in has a state of his own that erases him, and a rule brings him there.

///|
priv struct Caller_in {
  kept : @m.Field[Caller_in, Aboard, @m.Staged]
  phone : @m.Field[Caller_in, @m.Personal[String], @m.Fixed]
}

///|
let caller_in_pen : @m.Pen[Caller_in] = @m.pen(@m.name("CallerIn"), c => {
  kept: c.erases(c.state("kept", all=[On, Off], born=[On]), on=[Off]),
  phone: c.held_by_itself(c.col("phone", @m.personal(short))),
})

///|
let caller_in : @m.Entity[Caller_in] = caller_in_pen.entity()

///|
priv struct Mate {
  called : @m.Field[Mate, @m.Personal[String], @m.Fixed]
  aboard : @m.Field[Mate, Aboard, @m.Staged]
}

///|
let mate_pen : @m.Pen[Mate] = @m.pen(@m.name("Mate"), c => {
  called: c.held_by_itself(c.col("called", @m.personal(short))),
  aboard: c.erases(c.state("aboard", all=[On, Off], born=[On]), on=[Off]),
})

///|
let mate : @m.Entity[Mate] = mate_pen.entity()

///|
let mates : @m.Who[Mate] = @m.callers("mate", of=mate, live=m => {
  [(m[mate.f.aboard].among([On]), ashore_already)]
})

///|
priv enum Said {
  Said
  Unsaid
  Over
}

///|
impl @m.Choice for Said with fn text(self) {
  match self {
    Said => "said"
    Unsaid => "unsaid"
    Over => "over"
  }
}

///|
impl @m.State for Said with fn next(self) {
  match self {
    Said => [Unsaid, Over]
    Unsaid => [Over]
    Over => []
  }
}

///|
priv struct Was_he {
  no : @m.Field[Was_he, Int64, @m.Stamped]
  left : @m.Field[Was_he, @m.Id[Caller_in], @m.Link]
  mate : @m.Field[Was_he, @m.Id[Mate], @m.Link]
  said : @m.Field[Was_he, Said, @m.Staged]
}

///|
let was_he_pen : @m.Pen[Was_he] = @m.pen(@m.name("WasHe"), c => {
  no: c.sequence("no", within=[]),
  left: c.refers("left_id", caller_in.name),
  mate: c.refers("mate_id", mate.name),
  said: c.state("said", all=[Said, Unsaid, Over], born=[Said, Unsaid]),
})

///|
let was_he : @m.Entity[Was_he] = was_he_pen.entity()

///|
priv struct Mate_goes {
  mate : @m.Field[Mate_goes, @m.Id[Mate], @m.Told]
}

///|
let mate_goes : @m.Interaction[Mate_goes, Unit, @m.System] = @m.interaction(
  "MateGoes",
  who=@m.system,
  outcome=@m.done(),
  i => { mate: i.arg_id("mate_id", mate.name, @m.anyones()), },
)

///|
priv struct Phones {
  number : @m.Field[Phones, @m.Personal[String], @m.Shown]
}

///|
let phones_shown : @m.Grant[Caller_in] = @m.grant(
  "phones_shown",
  of=caller_in,
  to=@m.system,
  allows=(_, _) => @m.lit(true),
  shows=c => [c.phone.see()],
)

///|
let phones : @m.Query[Phones] = @m.query(
  "phones",
  of=caller_in,
  under=[phones_shown],
  at_most=10,
  q => { number: q.shows("number", caller_in.f.phone), },
  order=(c, _, _) => @m.sorted([c.id().asc()]),
)

///|
priv struct Says_he_was {
  left : @m.Field[Says_he_was, @m.Id[Caller_in], @m.Told]
  mate : @m.Field[Says_he_was, @m.Id[Mate], @m.Told]
  rows : @m.Appends[Says_he_was, Was_he]
}

///|
let says_he_was : @m.Interaction[Says_he_was, Unit, @m.System] = @m.interaction(
  "SaysHeWas",
  who=@m.system,
  outcome=@m.done(ignoring=[was_he.f.said.ignored()]),
  i => {
    left: i.arg_id(
      "left_id",
      caller_in.name,
      @m.anyones().on_its_own(why="he had no account"),
    ),
    mate: i.arg_id("mate_id", mate.name, @m.anyones()),
    rows: i.appends(was_he),
  },
  decide=(_, a, i) => {
    [
      was_he_pen.row(i.rows, [
        was_he.f.left.to(a[i.left]),
        was_he.f.mate.to(a[i.mate]),
        was_he.f.said.born(Said),
      ]),
    ]
  },
)

///|
/// `only`: he counts as the one only while it is said.
fn deck(only : Bool) -> Array[@m.Module] {
  let goes_too = (
    c : @m.Host[Caller_in, Was_he],
    e : @m.Event[Caller_in, Was_he],
  ) => {
    caller_in_pen.in_turn(
      @m.when(
        c[caller_in.f.kept].among([On]),
        caller_in_pen.apply(
          c.moves(caller_in.f.kept, from=[On], to=Off, or_refuse=ashore_already),
        ),
      ).otherwise(@m.skip(why="it is gone already")),
      by=[e[was_he.f.no].first_least()],
    )
  }
  [
    @m.module_(
      "contacts",
      [
        caller_in.part(),
        mate.part(),
        was_he.part(),
        mate_goes.part(),
        says_he_was.part(),
        phones.part(),
      ],
      wires=w => {
        w.when_asked(mate_goes, (i, _) => {
          [
            @m.at(mate, e => @m.by_id(e[i.mate]), (g, _) => {
              @m.always(
                mate_pen.apply(
                  g.moves(
                    mate.f.aboard,
                    from=[On],
                    to=Off,
                    or_refuse=ashore_already,
                  ),
                ),
              )
            }),
          ]
        })
        // He leaves: each saying of him is over, and what he had left goes with it.
        w.on(mate.f.aboard.enters(Off), [
          @m.each(
            was_he,
            within=was_he.f.mate,
            of=e => e.id(),
            where_=(x, _) => {
              x[was_he.f.said].among(if only { [Said] } else { [Said, Unsaid] })
            },
            through=@m.any_order(why="each is of another"),
            door=@m.still_open(why="who comes later finds him gone"),
            (x, _) => {
              @m.always(
                was_he_pen.apply(
                  x.moves(
                    was_he.f.said,
                    from=[Said, Unsaid],
                    to=Over,
                    or_refuse=ashore_already,
                  ),
                ),
              )
            },
          ),
        ])
        w.on(was_he.f.said.enters(Over), [
          @m.at(caller_in, e => @m.by_id(e[was_he.f.left]), (c, e) => {
            goes_too(c, e)
          }),
        ])
        // It is said only when he has left already.
        w.on(was_he.born(), [
          @m.at(was_he, _ => @m.own_row(), (x, _) => {
            @m.when(
              x[was_he.f.mate.then(mate.f.aboard)].among([Off]) &
              x[was_he.f.said].among([Said]),
              was_he_pen.apply(
                x.moves(
                  was_he.f.said,
                  from=[Said],
                  to=Over,
                  or_refuse=ashore_already,
                ),
              ),
            ).otherwise(@m.skip(why="he is here still"))
          }),
        ])
      },
    ),
  ]
}

///|
/// What can be read of the numbers, and what is kept.
async fn told_of_numbers(t : @trial.Trial) -> String {
  let word = (p : @m.Personal[String]) => {
    match p {
      Known(p) => p
      Erased => "erased"
    }
  }
  let read = t.app().ask(phones, by=t.door().system("the desk"), []).rows.map(r => {
    word(r[phones.f.number])
  })
  read.sort()
  let kept = t.rows(caller_in).map(r => word(r[caller_in.f.phone]))
  kept.sort()
  "read \{read.join(", ")}; kept \{kept.join(", ")}"
}

///|
async fn leaves_number(t : @trial.Trial, number : String) -> @m.Id[Caller_in] {
  t.seed(caller_in, [
    @trial.holds(caller_in.f.phone, @m.Personal::of(number)),
    @trial.holds(caller_in.f.kept, On),
  ])
}

///|
async fn a_mate(t : @trial.Trial) -> @m.Id[Mate] {
  t.seed(mate, [
    @trial.holds(mate.f.called, @m.Personal::of("Joe")),
    @trial.holds(mate.f.aboard, On),
  ])
}

///|
async fn he_goes(t : @trial.Trial, he : @m.Id[Mate]) -> Unit {
  ignore(
    t
    .app()
    .dispatch(mate_goes, by=t.door().system("the desk"), [
      mate_goes.f.mate.to(he),
    ]),
  )
}

///|
async fn it_was_he(
  t : @trial.Trial,
  one : @m.Id[Caller_in],
  he : @m.Id[Mate],
) -> Unit {
  ignore(
    t
    .app()
    .dispatch(says_he_was, by=t.door().system("the desk"), [
      says_he_was.f.left.to(one),
      says_he_was.f.mate.to(he),
    ]),
  )
}

///|
/// What becomes of two numbers, the first of which was left by one who then leaves the mates. `said`: what is said of
/// that when he leaves; None where nobody has said that it was he.
async fn after_he_left(
  store : @app.Store,
  only : Bool,
  said : Said?,
  late~ : Bool = false,
) -> String {
  let modules = deck(only)
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let one = leaves_number(t, "1")
  ignore(leaves_number(t, "2"))
  let he = a_mate(t)
  if said is Some(said) {
    ignore(
      t.seed(was_he, [
        @trial.holds(was_he.f.left, one),
        @trial.holds(was_he.f.mate, he),
        @trial.holds(was_he.f.said, said),
      ]),
    )
  }
  he_goes(t, he)
  if late {
    it_was_he(t, one, he)
  }
  let told = told_of_numbers(t)
  t.close()
  told
}

///|
let gone_with_him : String = "read 2, erased; kept 2, erased"

///|
let both_there : String = "read 1, 2; kept 1, 2"

///|
let ways_he_was : Array[(String, Bool, Said?, Bool, String)] = [
  ("it was he", false, Some(Said), false, gone_with_him),
  (
    "it was he, though that is taken back",
    false,
    Some(Unsaid),
    false,
    gone_with_him,
  ),
  ("only while it is said", true, Some(Said), false, gone_with_him),
  (
    "only while it is said, and it is taken back",
    true,
    Some(Unsaid),
    false,
    both_there,
  ),
  ("nobody says so", false, None, false, both_there),
  ("it is said when he has left already", false, None, true, gone_with_him),
]

///|
async test "what somebody has left before he had an account goes with him when he leaves" {
  for way in ways_he_was {
    let told = after_he_left(@app.sqlite(":memory:"), way.1, way.2, late=way.3)
    assert_eq((way.0, told), (way.0, way.4))
  }
}

///|
async test "what somebody has left before he had an account goes with him, on PostgreSQL" {
  for n, way in ways_he_was {
    @bench.on_postgres("left_before_\{n}", async fn(url) {
      let told = after_he_left(@app.postgres(url), way.1, way.2, late=way.3)
      assert_eq((way.0, told), (way.0, way.4))
    })
  }
}

///|
/// Whichever of the two is first, nothing is left of it.
async test "it is said that it was he while he leaves, on PostgreSQL" {
  @bench.on_postgres("left_meanwhile", async fn(url) {
    let t = @trial.Trial::open(
      deck(true),
      store=@app.postgres(url),
      starts_at=@m.at_ms(0L),
    )
    for round in 0..<40 {
      let one = leaves_number(t, "n\{round}")
      let he = a_mate(t)
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          @async.sleep(round * 7 % 20)
          it_was_he(t, one, he)
        })
        group.spawn_bg(async fn() {
          @async.sleep(round * 13 % 20)
          he_goes(t, he)
        })
      })
      assert_eq(
        (round, t.row(caller_in, one).unwrap()[caller_in.f.phone] is Erased),
        (round, true),
      )
    }
    t.close()
  })
}

///|
/// Nobody finds out by himself whose the number was: where no rule brings its row there, whoever reads the listing is told.
test "a number that no rule takes away is told of in the listing" {
  let erased_on = (modules : Array[@m.Module]) => {
    @app.listing(modules)
    .split("\n")
    .map(line => line.to_owned())
    .filter(line => line.has_prefix("CallerIn: ") || line.has_prefix("Mate: "))
    .collect()
  }
  @debug.debug_inspect(
    erased_on(deck(true)),
    content=(
      #|["CallerIn: kept = off", "Mate: aboard = off"]
    ),
  )
  @debug.debug_inspect(
    erased_on([@m.module_("contacts", [caller_in.part(), mate.part()])]),
    content=(
      #|[
      #|  "CallerIn: kept = off   [no rule brings one there, so nothing does]",
      #|  "Mate: aboard = off   [no rule brings one there, so nothing does]",
      #|]
    ),
  )
}
