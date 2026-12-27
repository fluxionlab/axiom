// Two who are tied to one another, in no order: what may be said of the key that keeps them to one tie, each said
// once and left out once. A row that says them the other way round is of the same two, and is not the same row.

///|
priv enum Knot {
  Tight
  Undone
}

///|
impl @m.Choice for Knot with fn text(self) {
  match self {
    Tight => "tight"
    Undone => "undone"
  }
}

///|
impl @m.State for Knot with fn next(self) {
  match self {
    Tight => [Undone]
    Undone => []
  }
}

///|
priv struct Tie {
  one : @m.Field[Tie, @m.Id[Sailor], @m.Link]
  other : @m.Field[Tie, @m.Id[Sailor], @m.Link]
  no : @m.Field[Tie, Int64, @m.Stamped]
  knot : @m.Field[Tie, Knot, @m.Staged]
}

///|
let tied_already : @m.Refusal = @m.refusal("tied_already")

///|
let tied_to_himself : @m.Refusal = @m.refusal("tied_to_himself")

///|
fn tie_pen(name : String, key : (Tie) -> @m.Key[Tie]) -> @m.Pen[Tie] {
  @m.pen(
    @m.name(name),
    c => {
      one: c.refers("one_id", sailor.name),
      other: c.refers("other_id", sailor.name),
      no: c.sequence("no", within=[]),
      knot: c.state("knot", all=[Tight, Undone], born=[Tight, Undone]),
    },
    keys=t => [key(t)],
  )
}

///|
priv struct Ties {
  one : @m.Field[Ties, @m.Id[Sailor], @m.Told]
  other : @m.Field[Ties, @m.Id[Sailor], @m.Told]
  undone : @m.Field[Ties, Bool, @m.Told]
  rows : @m.Appends[Ties, Tie]
}

///|
priv struct Tying {
  tie : @m.Entity[Tie]
  ties : @m.Interaction[Ties, Knot, @m.System]
  shown : @m.Query[Shown_tie]
}

///|
priv struct Shown_tie {
  no : @m.Field[Shown_tie, Int64, @m.Shown]
}

///|
fn tying(name : String, key : (Tie) -> @m.Key[Tie]) -> Tying {
  let pen = tie_pen(name, key)
  let tie = pen.entity()
  let ties = @m.interaction(
    "\{name}s",
    who=@m.system,
    outcome=tie.outcome(t => t.knot),
    i => {
      one: i.arg_id("one_id", sailor.name, @m.anyones()),
      other: i.arg_id("other_id", sailor.name, @m.anyones()),
      undone: i.arg("undone", @m.bool),
      rows: i.appends(tie),
    },
    decide=(_, a, i) => {
      [
        pen.row(i.rows, [
          tie.f.one.to(a[i.one]),
          tie.f.other.to(a[i.other]),
          tie.f.knot.born(if a[i.undone] { Undone } else { Tight }),
        ]),
      ]
    },
  )
  let numbers = @m.grant(
    "numbers_of_\{name}",
    of=tie,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=t => [t.no.see(), t.knot.see()],
  )
  let shown = @m.query(
    "all_\{name}",
    of=tie,
    under=[numbers],
    at_most=10,
    q => { no: q.shows("no", tie.f.no), },
    order=(t, _, _) => @m.sorted([t[tie.f.no].asc()]),
  )
  { tie, ties, shown, }
}

///|
/// What comes of tying these, one after the other: `ab`, and `ab!` where it is undone from the start.
async fn tied(store : @app.Store, by : Tying, all : Array[String]) -> String {
  let modules = [
    @m.module_("knots", [
      sailor.part(),
      by.tie.part(),
      by.ties.part(),
      by.shown.part(),
    ]),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let who = Map([])
  for nick in ["a", "b"] {
    who[nick] = t.seed(sailor, [@trial.holds(sailor.f.nick, nick)])
  }
  let ties = by.ties
  let out = []
  for word in all {
    let two = word.to_array()
    let said = try {
      let done = t
        .app()
        .dispatch(ties, by=t.door().system("the mate"), [
          ties.f.one.to(who[two[0].to_string()]),
          ties.f.other.to(who[two[1].to_string()]),
          ties.f.undone.to(two.length() > 2),
        ])
      let back = match done.given(by.tie.f.no) {
        Some(no) => " no \{no}"
        None => ""
      }
      "\{if done.changed { "made" } else { "there" }}\{back}"
    } catch {
      @m.Refused(code~, ..) => code
      error => raise error
    }
    out.push("\{word} \{said}")
  }
  out.push("\{t.rows(by.tie).length()} rows")
  t.close()
  out.join(", ")
}

///|
let ways_to_tie : Array[(String, (Tie) -> @m.Key[Tie], Array[String], String)] = [
  (
    "nothing said",
    t => {
      @m.pair_key(
        t.one,
        t.other,
        itself=RefusedAs(tied_to_himself),
        or_refuse=tied_already,
      )
    },
    ["ab!", "ab", "ba", "aa", "ab!"],
    "ab! made, ab tied_already, ba tied_already, aa tied_to_himself, ab! tied_already, 1 rows",
  ),
  (
    "only while it is tight, and he may be tied to himself",
    t => {
      @m.pair_key(
        t.one,
        t.other,
        itself=Allowed,
        while_=t.knot.in_([Tight]),
        or_refuse=tied_already,
      )
    },
    ["ab!", "ab!", "ba", "ab", "ab!", "aa", "aa", "bb"],
    "ab! made, ab! made, ba made, ab tied_already, ab! made, aa made, aa tied_already, bb made, 6 rows",
  ),
  (
    "the same told again",
    t => {
      @m.pair_key(
        t.one,
        t.other,
        itself=RefusedAs(tied_to_himself),
        replays=true,
        or_refuse=tied_already,
      )
    },
    ["ab", "ab", "ba", "ab!", "aa"],
    "ab made, ab there, ba tied_already, ab! tied_already, aa tied_to_himself, 1 rows",
  ),
  (
    "the same told again, and its number is handed back",
    t => {
      @m.pair_key(
        t.one,
        t.other,
        itself=RefusedAs(tied_to_himself),
        replays=true,
        gives_back=[t.no.col()],
        or_refuse=tied_already,
      )
    },
    ["ab", "ab", "ba", "ab!", "aa"],
    "ab made, ab there no 1, ba tied_already, ab! tied_already, aa tied_to_himself, 1 rows",
  ),
]

///|
async test "two in no order are tied once: what may be said of that, and what comes of it" {
  for n, way in ways_to_tie {
    let by = tying("Tie\{n}", way.1)
    assert_eq((way.0, tied(@app.sqlite(":memory:"), by, way.2)), (way.0, way.3))
  }
}

///|
async test "two in no order are tied once, on PostgreSQL" {
  for n, way in ways_to_tie {
    let by = tying("Tie\{n}", way.1)
    @bench.on_postgres("pairs_\{n}", async fn(url) {
      assert_eq((way.0, tied(@app.postgres(url), by, way.2)), (way.0, way.3))
    })
  }
}
