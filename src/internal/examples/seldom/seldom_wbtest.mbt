// What no other example has a use for, done once: whom a member of a crew stands for, a reference inside a group that
// rows are counted by, a reference to one of several that is to none, a state that whoever asks is not told of, the
// first of values that may be absent, what a key hands back, and a page that begins where a text says.

///|
priv enum Weather {
  Fair
  Foul
}

///|
impl @m.Choice for Weather with fn text(self) {
  match self {
    Fair => "fair"
    Foul => "foul"
  }
}

///|
priv enum Entered {
  Rough
  Clean
}

///|
impl @m.Choice for Entered with fn text(self) {
  match self {
    Rough => "rough"
    Clean => "clean"
  }
}

///|
impl @m.State for Entered with fn next(self) {
  match self {
    Rough => [Clean]
    Clean => []
  }
}

///|
priv struct Sailor {
  nick : @m.Field[Sailor, String, @m.Fixed]
}

///|
priv struct Ship {
  title : @m.Field[Ship, String, @m.Fixed]
  first_depth : @m.Field[Ship, Int64?, @m.Derived]
}

///|
/// A sailor on a ship.
priv struct Hand {
  ship : @m.Field[Hand, @m.Id[Ship], @m.Link]
  sailor : @m.Field[Hand, @m.Id[Sailor], @m.Link]
}

///|
priv struct Watch {
  ship : @m.Field[Watch, @m.Id[Ship], @m.Link]
  bell : @m.Field[Watch, Int64, @m.Fixed]
}

///|
priv struct Entry {
  on : @m.Placed[Entry, Watch, @m.Fixed]
  by : @m.Field[Entry, @m.Id[Sailor], @m.Link]
  about : @m.OneOf[Entry]
  hand : @m.Field[Entry, @m.Id[Hand]?, @m.Picked]
  other_ship : @m.Field[Entry, @m.Id[Ship]?, @m.Picked]
  line : @m.Field[Entry, String, @m.Fixed]
  depth : @m.Field[Entry, Int64?, @m.Fixed]
  forecast : @m.Field[Entry, Weather, @m.Fixed]
  found : @m.Field[Entry, Weather, @m.Fixed]
  state : @m.Field[Entry, Entered, @m.Staged]
}

///|
let line_there : @m.Refusal = @m.refusal("line_there")

///|
let sailor_pen : @m.Pen[Sailor] = @m.pen(@m.name("Sailor"), c => {
  nick: c.col("nick", @m.not_personal(@m.text(least=1, most=20))),
})

///|
let sailor : @m.Entity[Sailor] = sailor_pen.entity()

///|
let ship_pen : @m.Pen[Ship] = @m.pen(@m.name("Ship"), c => {
  title: c.col("title", @m.not_personal(@m.text(least=1, most=20))),
  first_depth: c.derived("first_depth", @m.opt(@m.int)),
})

///|
let ship : @m.Entity[Ship] = ship_pen.entity()

///|
let hand_pen : @m.Pen[Hand] = @m.pen(@m.name("Hand"), c => {
  ship: c.refers("ship_id", ship.name),
  sailor: c.refers("sailor_id", sailor.name),
})

///|
let hand : @m.Entity[Hand] = hand_pen.entity()

///|
let watch : @m.Group[Watch] = @m.group("Watch", c => {
  ship: c.refers("ship_id", ship.name),
  bell: c.col("bell", @m.int),
})

///|
let entry_pen : @m.Pen[Entry] = @m.pen(
  @m.name("Entry"),
  c => {
    let about = c.points_to_one(or_none=true)
    {
      on: c.group("on", watch),
      by: c.refers("by_id", sailor.name),
      about,
      hand: about.refers("hand_id", hand.name),
      other_ship: about.refers("other_ship_id", ship.name),
      line: c.col("line", @m.not_personal(@m.text(least=1, most=20))),
      depth: c.col("depth", @m.opt(@m.int)),
      forecast: c.col("forecast", @m.one_of([Fair, Foul])),
      found: c.col("found", @m.one_of([Fair, Foul])),
      state: c.state("state", all=[Rough, Clean], born=[Rough, Clean]),
    }
  },
  keys=e => {
    [
      @m.key(
        [e.line.col()],
        replays=true,
        gives_back=[e.depth.col()],
        or_refuse=line_there,
      ),
    ]
  },
)

///|
let entry : @m.Entity[Entry] = entry_pen.entity()

///|
let afloat : @m.Who[Sailor] = @m.callers("afloat", of=sailor)

///|
let aboard : @m.Who[Hand] = @m.acting(
  "aboard",
  of=hand,
  through=hand.f.sailor,
  as_=afloat,
  live=_ => [],
)

///|
priv struct Enter {
  ship : @m.Field[Enter, @m.Id[Ship], @m.Told]
  line : @m.Field[Enter, String, @m.Told]
  depth : @m.Field[Enter, Int64?, @m.Told]
  found : @m.Field[Enter, Weather, @m.Told]
  bell : @m.Field[Enter, Int64, @m.Told]
  rows : @m.Appends[Enter, Entry]
}

///|
fn[S] an_enter(
  name : String,
  outcome : @m.Outcome[S],
) -> @m.Interaction[Enter, S, Hand] {
  @m.interaction(
    name,
    who=aboard,
    outcome~,
    i => {
      ship: i.arg_id("ship_id", ship.name, @m.anyones()),
      line: i.arg("line", @m.not_personal(@m.text(least=1, most=20))),
      depth: i.arg("depth", @m.opt(@m.int)),
      bell: i.arg("bell", @m.int),
      found: i.arg("found", @m.one_of([Fair, Foul])),
      rows: i.appends(entry),
    },
    decide=(ctx, a, i) => {
      let e = entry.f
      [
        entry_pen.row(
          i.rows,
          [
            e.on.link(watch.f.ship).to(a[i.ship]),
            e.on.col(watch.f.bell).to(a[i.bell]),
            e.by.to(ctx.caller(afloat)),
            ..e.about.none(),
            e.line.to(a[i.line]),
            e.depth.to(a[i.depth]),
            e.forecast.to(Fair),
            e.found.to(a[i.found]),
            e.state.born(if a[i.found] is Fair { Clean } else { Rough }),
          ],
        ),
      ]
    },
  )
}

///|
/// It says itself in which state it is made, and whoever calls it need not know.
let enter : @m.Interaction[Enter, Unit, Hand] = an_enter(
  "Enter",
  @m.done(ignoring=[entry.f.state.ignored()]),
)

///|
let enter_and_tell : @m.Interaction[Enter, Entered, Hand] = an_enter(
  "EnterAndTell",
  entry.outcome(e => e.state),
)

///|
priv struct Entries {
  among : @m.Field[Entries, Array[@m.Id[Ship]], @m.Given]
  line : @m.Field[Entries, String, @m.Shown]
  by : @m.Field[Entries, @m.Id[Sailor], @m.Shown]
}

///|
let to_everybody : @m.Grant[Entry] = @m.grant(
  "to_everybody",
  of=entry,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=e => {
    [
      e.line.see(),
      e.by.see(),
      e.on.link(watch.f.ship).see(),
      e.forecast.see(),
      e.found.see(),
      e.depth.see(),
    ]
  },
)

///|
/// Of these ships, where the weather was as it was foretold.
let entries : @m.Query[Entries] = @m.query(
  "entries",
  of=entry,
  under=[to_everybody],
  at_most=1,
  q => {
    among: q.arg_ids("among", ship.name),
    line: q.shows("line", entry.f.line),
    by: q.shows("by", entry.f.by),
  },
  where_=(e, a, q) => {
    e[entry.f.on.link(watch.f.ship)].in_list(a[q.among]) &
    e[entry.f.forecast].same_choice(e[entry.f.found])
  },
  order=(e, _, _) => @m.sorted([e[entry.f.line].asc()]),
)

///|
async fn a_log(store : @app.Store) -> Unit {
  let modules = [
    @m.module_(
      "log",
      [
        sailor.part(),
        ship.part(),
        hand.part(),
        entry.part(),
        enter.part(),
        enter_and_tell.part(),
        entries.part(),
      ],
      wires=w => {
        w.compute(
          ship.f.first_depth,
          @m.earliest_opt(
            entry,
            by=entry.f.on.link(watch.f.ship),
            value=e => e[entry.f.depth],
            order=e => e[entry.f.on.col(watch.f.bell)],
          ),
        )
      },
    ),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let app = t.app()
  let ann = t.seed(sailor, [@trial.holds(sailor.f.nick, "ann")])
  let brig = t.seed(ship, [@trial.holds(ship.f.title, "brig")])
  let sloop = t.seed(ship, [@trial.holds(ship.f.title, "sloop")])
  let on_brig = t.seed(hand, [
    @trial.holds(hand.f.ship, brig),
    @trial.holds(hand.f.sailor, ann),
  ])
  let by = t
    .door()
    .signed_in(afloat, ann, until=@m.at_ms(0L).plus(@m.days(1)))
    .acting(aboard, on_brig)
  let enters = async fn(
    to,
    line : String,
    depth : Int64?,
    found,
    bell : Int64,
  ) {
    app.dispatch(enter, by~, [
      enter.f.ship.to(to),
      enter.f.line.to(line),
      enter.f.depth.to(depth),
      enter.f.found.to(found),
      enter.f.bell.to(bell),
    ]) catch {
      @app.Broken::Broken(why) => fail(why)
      err => raise err
    }
  }
  ignore(enters(brig, "a", None, Fair, 1L))
  ignore(enters(brig, "b", Some(7L), Fair, 2L))
  ignore(enters(brig, "c", Some(9L), Foul, 3L))
  ignore(enters(sloop, "d", Some(3L), Fair, 4L))
  // What is made is made for the sailor behind the hand, is about nothing, and says nothing of its state.
  let rows = t.rows(entry)
  let states = rows.map(r => {
    "\{r[entry.f.line]} \{@m.Choice::text(r[entry.f.state])}"
  })
  states.sort()
  @debug.assert_eq(states, ["a clean", "b clean", "c rough", "d clean"])
  assert_true(rows.all(r => r[entry.f.by] == ann))
  assert_true(
    rows.all(r => r[entry.f.hand] is None && r[entry.f.other_ship] is None),
  )
  // The first row has no depth: that is what the first is.
  @debug.assert_eq(t.row(ship, brig).unwrap()[ship.f.first_depth], None)
  @debug.assert_eq(t.row(ship, sloop).unwrap()[ship.f.first_depth], Some(3L))
  // Told again, the key hands back what stands in the row that is there.
  let again = app.dispatch(enter_and_tell, by~, [
    enter.f.ship.to(sloop),
    enter.f.line.to("d"),
    enter.f.depth.to(Some(3L)),
    enter.f.found.to(Fair),
    enter.f.bell.to(4L),
  ])
  assert_false(again.changed)
  assert_true(again.result is Clean)
  @debug.assert_eq(again.given(entry.f.depth), Some(Some(3L)))
  // Where a page has ended goes out and comes in again as text.
  let among = [entries.f.among.to([brig, sloop])]
  let read = []
  let mut after : @app.Cursor? = None
  while true {
    let page = app.ask(entries, by=@m.not_signed_in, among, after?)
    read.append(page.rows.map(r => r[entries.f.line]))
    guard page.next is Some(next) else { break }
    after = Some(@app.Cursor::parse(next.text))
  }
  @debug.assert_eq(read, ["a", "b", "d"])
  t.close()
}

///|
async test "what no other example has a use for" {
  a_log(@app.sqlite(":memory:"))
}

///|
async test "what no other example has a use for, on PostgreSQL" {
  @bench.on_postgres("seldom", async fn(url) { a_log(@app.postgres(url)) })
}
