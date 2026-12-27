// Posters in a bowl, each on a panel of its own, with a pin pinned to it. Whoever wrote them goes, and what they say
// is erased; the bowl is thrown away with all that is in it; or each poster makes room for a new one. What is told
// anew of each panel is read for all of them at once.

///|
struct Panel {
  hall : @m.Field[Panel, @m.Id[Hall], @m.Link]
  porters : @m.Field[Panel, Int64, @m.Fixed]
  /// How high it hangs. Nothing goes by that.
  height : @m.Field[Panel, Int64, @m.Mutable]
  many : @m.Field[Panel, Int64, @m.Derived]
  last : @m.Field[Panel, Int64?, @m.Derived]
}

///|
let panel_pen : @m.Pen[Panel] = @m.pen(@m.name("Panel"), c => {
  hall: c.refers("hall_id", hall.name),
  porters: c.col("porters", @m.int),
  height: c.mutable("height", @m.int),
  many: c.derived("many", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let panel : @m.Entity[Panel] = panel_pen.entity()

///|
/// Whether it is on record of a panel hangs on another row, which nothing else here reads.
let looked_after : @m.Condition[Panel] = @m.condition(
  "looked_after",
  of=panel,
  x => x[panel.f.porters].at_least(@m.lit(1L)),
)

///|
struct Bowl {
  state : @m.Field[Bowl, Phase, @m.Staged]
}

///|
let bowl_pen : @m.Pen[Bowl] = @m.pen(@m.name("Bowl"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let bowl : @m.Entity[Bowl] = bowl_pen.entity()

///|
struct Poster {
  bowl : @m.Field[Poster, @m.Id[Bowl], @m.Link]
  panel : @m.Field[Poster, @m.Id[Panel], @m.Link]
  /// Where it would go if it had been marked often.
  spare : @m.Field[Poster, @m.Id[Panel], @m.Link]
  marks : @m.Field[Poster, Int64, @m.Mutable]
  owner : @m.Field[Poster, @m.Id[Patron], @m.Link]
  nr : @m.Field[Poster, Int64, @m.Fixed]
  body : @m.Field[Poster, @m.Personal[String], @m.Fixed]
  state : @m.Field[Poster, Phase, @m.Staged]
}

///|
fn poster_columns(c : @m.Columns[Poster]) -> Poster {
  let owner = c.refers("owner_id", patron.name)
  {
    bowl: c.refers("bowl_id", bowl.name, on_remove=RemoveToo),
    panel: c.refers("panel_id", panel.name),
    spare: c.refers("spare_id", panel.name),
    marks: c.mutable("marks", @m.int),
    owner,
    nr: c.col("nr", @m.int),
    body: c.held_by(
      c.col("body", @m.personal(@m.text(least=1, most=200))),
      owner,
    ),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  }
}

///|
let bare_poster : @m.Entity[Poster] = @m.pen(@m.name("Poster"), poster_columns).entity()

///|
/// A poster that is still up, by a name.
let up : @m.Who[Poster] = @m.callers("poster", of=bare_poster, live=x => {
  [(x[bare_poster.f.state].among([Open]), over)]
})

///|
let poster_pen : @m.Pen[Poster] = @m.pen(@m.name("Poster"), poster_columns, checks=c => {
  [
    @m.check(
      x => x[c.nr].at_least(@m.lit(0L)) | up.is_live(x.id()).negate(),
      or_refuse=over,
    ),
  ]
})

///|
let poster : @m.Entity[Poster] = poster_pen.entity()

///|
struct Pin {
  poster : @m.Field[Pin, @m.Id[Poster], @m.Link]
}

///|
let pin_pen : @m.Pen[Pin] = @m.pen(@m.name("Pin"), c => {
  poster: c.refers("poster_id", poster.name, on_remove=RemoveToo),
})

///|
let pin : @m.Entity[Pin] = pin_pen.entity()

///|
/// Torn off when a poster comes down. They are numbered on each panel by themselves.
struct Shred {
  panel : @m.Field[Shred, @m.Id[Panel], @m.Link]
  no : @m.Field[Shred, Int64, @m.Stamped]
}

///|
let shred_pen : @m.Pen[Shred] = @m.pen(
  @m.name("Shred"),
  c => {
    let panel = c.refers("panel_id", panel.name)
    { panel, no: c.sequence("no", within=[panel.col()]), }
  },
  keys=c => [@m.key([c.panel.col(), c.no.col()], replays=false, or_refuse=over)],
)

///|
let shred : @m.Entity[Shred] = shred_pen.entity()

///|
/// That a poster has been on this panel, once for good.
struct Trace {
  panel : @m.Field[Trace, @m.Id[Panel], @m.Link]
  nr : @m.Field[Trace, Int64, @m.Fixed]
}

///|
let trace_pen : @m.Pen[Trace] = @m.pen(
  @m.name("Trace"),
  c => { panel: c.refers("panel_id", panel.name), nr: c.col("nr", @m.int), },
  keys=c => [@m.key([c.panel.col(), c.nr.col()], replays=true, or_refuse=over)],
)

///|
let trace : @m.Entity[Trace] = trace_pen.entity()

///|
struct Pins {
  many : @m.Field[Pins, Int64, @m.Told]
  /// All panels in one hall, or each in its own.
  one : @m.Field[Pins, Bool, @m.Told]
  halls : @m.Appends[Pins, Hall]
  bowls : @m.Appends[Pins, Bowl]
  patrons : @m.Appends[Pins, Patron]
  panels : @m.Appends[Pins, Panel]
  posters : @m.Appends[Pins, Poster]
  pins : @m.Appends[Pins, Pin]
  traces : @m.Appends[Pins, Trace]
}

///|
let pins : @m.Interaction[Pins, Unit, @m.System] = @m.interaction(
  "Pins",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    one: i.arg("one", @m.bool),
    halls: i.appends(hall),
    bowls: i.appends(bowl),
    patrons: i.appends(patron),
    panels: i.appends(panel),
    posters: i.appends(poster),
    pins: i.appends(pin),
    traces: i.appends(trace),
  },
  decide=(ctx, args, i) => {
    let at = bowl_pen.numbered(ctx, i.bowls, [bowl.f.state.born(Open)])
    let by = patron_pen.numbered(ctx, i.patrons, [
      patron.f.name.to(@m.Personal::of("Bea")),
      patron.f.state.born(Open),
    ])
    let out = [at.row(), by.row()]
    let mut first = None
    let mut its = hall_pen.numbered(ctx, i.halls, [hall.f.state.born(Open)])
    out.push(its.row())
    for nr in 0L..<args[i.many] {
      if nr > 0L && !args[i.one] {
        its = hall_pen.numbered(ctx, i.halls, [hall.f.state.born(Open)])
        out.push(its.row())
      }
      let on = panel_pen.numbered(ctx, i.panels, [
        panel.f.hall.to(its.id()),
        panel.f.porters.to(1L),
        panel.f.height.to(0L),
      ])
      if first is None {
        first = Some(on.id())
      }
      let one = poster_pen.numbered(ctx, i.posters, [
        poster.f.bowl.to(at.id()),
        poster.f.panel.to(on.id()),
        poster.f.spare.to(first.unwrap()),
        poster.f.marks.to(0L),
        poster.f.owner.to(by.id()),
        poster.f.nr.to(nr),
        poster.f.body.to(@m.Personal::of("yes")),
        poster.f.state.born(Open),
      ])
      out.append([
        on.row(),
        one.row(),
        pin_pen.row(i.pins, [pin.f.poster.to(one.id())]),
        trace_pen.row(i.traces, [trace.f.panel.to(on.id()), trace.f.nr.to(nr)]),
      ])
    }
    out
  },
)

///|
struct Of_bowl {
  bowl : @m.Field[Of_bowl, @m.Id[Bowl], @m.Told]
}

///|
struct Of_patron {
  patron : @m.Field[Of_patron, @m.Id[Patron], @m.Told]
}

///|
fn of_bowl(name : String) -> @m.Interaction[Of_bowl, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    bowl: i.arg_id("bowl_id", bowl.name, @m.anyones()),
  })
}

///|
let throws_away : @m.Interaction[Of_bowl, Unit, @m.System] = of_bowl(
  "ThrowsAway",
)

///|
let makes_room : @m.Interaction[Of_bowl, Unit, @m.System] = of_bowl("MakesRoom")

///|
let takes_down : @m.Interaction[Of_bowl, Unit, @m.System] = of_bowl("TakesDown")

///|
let goes_away : @m.Interaction[Of_patron, Unit, @m.System] = @m.interaction(
  "GoesAway",
  who=@m.system,
  outcome=@m.done(),
  i => { patron: i.arg_id("patron_id", patron.name, @m.anyones()), },
)

///|
struct Of_hall {
  hall : @m.Field[Of_hall, @m.Id[Hall], @m.Told]
}

///|
let hangs_higher : @m.Interaction[Of_hall, Unit, @m.System] = @m.interaction(
  "HangsHigher",
  who=@m.system,
  outcome=@m.done(),
  i => { hall: i.arg_id("hall_id", hall.name, @m.anyones()), },
)

///|
let told_anew : @m.Module = @m.module_(
  "told_anew",
  [
    hall.part(),
    patron.part(),
    bowl.part(),
    panel.part(),
    poster.part(),
    pin.part(),
    shred.part(),
    trace.part(),
    pins.part(),
    throws_away.part(),
    makes_room.part(),
    takes_down.part(),
    goes_away.part(),
    hangs_higher.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    let f = poster.f
    let says_yes = (x : @m.Raw[Poster, @m.Plain]) => {
      x[f.body].or_erased(@m.lit("nothing")).equals(@m.lit("yes")) &
      x[f.state].among([Open])
    }
    w.compute(panel.f.many, @m.count(poster, by=f.panel, where_=says_yes))
    w.compute(
      panel.f.last,
      @m.latest(
        poster,
        by=f.panel,
        value=x => x[f.nr],
        order=x => x[f.nr],
        where_=says_yes,
      ),
    )
    w.compute(
      hall.f.total,
      @m.count(panel, by=panel.f.hall, where_=x => x.holds(looked_after)),
    )
    w.when_asked(goes_away, (i, _) => {
      [
        @m.at(
          patron,
          e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
          (x, _) => goes(patron_pen, x, patron.f.state, Done),
        ),
      ]
    })
    w.when_asked(hangs_higher, (i, _) => {
      [
        @m.each(
          panel,
          within=panel.f.hall,
          of=e => e[i.hall],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (x, _) => {
            @m.always(
              panel_pen.apply(
                x.set(panel.f.height, x[panel.f.height] + @m.lit(1L)),
              ),
            )
          },
        ),
      ]
    })
    w.when_asked(throws_away, (i, _) => {
      [
        @m.at(bowl, e => @m.by_id(e[i.bowl], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => @m.always(bowl_pen.apply(x.remove()))),
      ]
    })
    w.when_asked(takes_down, (i, _) => {
      [
        @m.each(
          poster,
          within=f.bowl,
          of=e => e[i.bowl],
          missing=not_found,
          where_=(x, _) => x[f.state].among([Open]),
          (x, _) => goes(poster_pen, x, f.state, Ended),
        ),
      ]
    })
    // Each comes down for itself, and causes this for itself. It is marked first, and nobody can tell before that
    // it is still on its own panel that it leaves something.
    let panel_of = (x : @m.Host[Poster, Poster]) => {
      @m.choose(x[f.marks].at_least(@m.lit(9L)), x[f.spare], x[f.panel])
    }
    w.on(f.state.enters(Ended), [
      @m.at(poster, _ => @m.own_row(), (x, e) => {
        poster_pen.in_turn(
          place=0,
          by=[e[f.nr].first_least()],
          @m.always(poster_pen.apply(x.set(f.marks, x[f.marks] + @m.lit(1L)))),
        )
      }),
      @m.at(poster, _ => @m.own_row(), (x, e) => {
        poster_pen.in_turn(
          place=1,
          by=[e[f.nr].first_least()],
          shred_pen.in_turn(
            by=[e[f.nr].first_least()],
            trace_pen.in_turn(
              by=[e[f.nr].first_least()],
              @m.always(
                poster_pen.apply(
                  shred_pen.born(_ => [shred.f.panel.from(panel_of(x))]),
                  more=[
                    trace_pen.born(_ => {
                      [
                        trace.f.panel.from(panel_of(x)),
                        trace.f.nr.from(x[f.nr]),
                      ]
                    }),
                  ],
                ),
              ),
            ),
          ),
        )
      }),
    ])
    w.when_asked(makes_room, (i, _) => {
      [
        @m.each(
          poster,
          within=f.bowl,
          of=e => e[i.bowl],
          missing=not_found,
          where_=(x, _) => x[f.state].among([Open]),
          through=poster_pen.rows_in_turn(by=[f.nr.rising()]),
          (x, _) => {
            @m.always(
              poster_pen.apply(
                x.moves(f.state, from=[Open], to=Done, or_refuse=over),
                more=[
                  poster_pen.born(_ => {
                    [
                      f.bowl.from(x[f.bowl]),
                      f.panel.from(x[f.panel]),
                      f.spare.from(x[f.spare]),
                      f.marks.from(x[f.marks]),
                      f.owner.from(x[f.owner]),
                      f.nr.from(x[f.nr] + @m.lit(1000L)),
                      f.body.from(x[f.body]),
                      f.state.born(Open),
                    ]
                  }),
                ],
              ),
            )
          },
        ),
      ]
    })
  },
)

///|
/// What is wrong once this is done to so many posters: read more often where there are more, or told wrongly.
async fn told_anew_of(
  does : async (Yard, String, String) -> Unit,
  good : String,
) -> String? {
  told_apart(sent_anew(does, good, [1, 4, 12, 60]))
}

///|
/// What is sent when this is done to so many posters, after which `good` holds of every panel.
async fn sent_anew(
  does : async (Yard, String, String) -> Unit,
  good : String,
  amounts : Array[Int32],
) -> Array[(Int32, Array[Sent])] {
  let all = []
  for many in amounts {
    let under : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let yard = Yard::open(under, told_anew, [])
    let born = yard.does(pins, yard.door.system("the yard"), [
        pins.f.many.to(many.to_int64()),
        pins.f.one.to(false),
      ]).born
    let id = (entity : String) => {
      born.iter().find_first(r => r.entity == entity).unwrap().id
    }
    let sent = yard.watched.during(() => does(yard, id("Bowl"), id("Patron"))) catch {
      @run.Stop::Broken(why) => fail(why)
      error => raise error
    }
    all.push((many, sent))
    let rows = yard.watched.under.query(
      "SELECT count(*) FROM \"Panel\" p JOIN \"Hall\" h ON h.\"id\" = p.\"hall_id\" WHERE \{good}",
      [],
    )
    assert_eq(rows[0].get_at(0), Some(Int(many.to_int64())))
    under.close()
  }
  all
}

///|
async test "somebody is erased, and what is told anew above each of his is read at once" {
  let wrong = told_anew_of(
    async fn(yard, _, patron_id) {
      ignore(
        yard.does(goes_away, yard.door.system("the yard"), [
          goes_away.f.patron.to(@m.Id::parse(patron_id)),
        ]),
      )
    },
    "p.\"many\" = 0 AND p.\"last\" IS NULL",
  )
  if wrong is Some(why) {
    fail(why)
  }
}

///|
async test "a row that is being made is not looked for, though what is asked of it asks of itself by its id" {
  let wrong = told_anew_of(
    async fn(yard, bowl_id, _) {
      ignore(
        yard.does(makes_room, yard.door.system("the yard"), [
          makes_room.f.bowl.to(@m.Id::parse(bowl_id)),
        ]),
      )
    },
    "p.\"many\" = 1 AND p.\"last\" >= 1000",
  )
  if wrong is Some(why) {
    fail(why)
  }
}

///|
async test "what goes along with a row that goes is read at once, and what goes along with that" {
  let wrong = told_anew_of(
    async fn(yard, bowl_id, _) {
      ignore(
        yard.does(throws_away, yard.door.system("the yard"), [
          throws_away.f.bowl.to(@m.Id::parse(bowl_id)),
        ]),
      )
    },
    "p.\"many\" = 0 AND p.\"last\" IS NULL",
  )
  if wrong is Some(why) {
    fail(why)
  }
}

///|
/// The trace of each is there already: it is the same thing told again. Which panel each leaves something on is not
/// known before its turn, its own or the spare one, so numbers are drawn for both and those of the other go back: that is
/// the second time `_Number_` is written. The spare one is that of the first: where there is one poster alone they are
/// the same, and nothing goes back.
async test "many causes in one layer each bear a row that is numbered on its own, and one that is there already" {
  let all = sent_anew(
    async fn(yard, bowl_id, _) {
      ignore(
        yard.does(takes_down, yard.door.system("the yard"), [
          takes_down.f.bowl.to(@m.Id::parse(bowl_id)),
        ]),
      )
    },
    "p.\"many\" = 0 AND (SELECT count(*) FROM \"Shred\" s WHERE s.\"panel_id\" = p.\"id\" AND s.\"no\" = 1) = 1 AND (SELECT count(*) FROM \"Trace\" t WHERE t.\"panel_id\" = p.\"id\") = 1",
    [1, 2, 3, 4, 12, 20, 60],
  )
  assert_eq(
    all.map(one => {
      let numbers = one.1
        .iter()
        .filter(s => s.sql.has_prefix("INSERT INTO \"_Number_\""))
        .count()
      (one.0, one.1.length(), numbers)
    }),
    [
      (1, 25, 1),
      (2, 26, 2),
      (3, 26, 2),
      (4, 26, 2),
      (12, 26, 2),
      (20, 26, 2),
      (60, 26, 2),
    ],
  )
  if told_apart(all[1:].to_owned()) is Some(why) {
    fail(why)
  }
}

///|
/// The total of the hall goes by how many look after each panel, and they are as many as before.
async test "nothing a total goes by is another, and the total is not written" {
  for many in [1, 4, 60] {
    let yard = Yard::open(@driver.SqliteDriver::open_memory(), told_anew, [])
    let system = yard.door.system("the yard")
    let at = yard.does(pins, system, [
        pins.f.many.to(many.to_int64()),
        pins.f.one.to(true),
      ]).born
      .iter()
      .find_first(r => r.entity == "Hall")
      .unwrap().id
    let sent = yard.watched.during(() => {
      ignore(
        yard.does(hangs_higher, system, [
          hangs_higher.f.hall.to(@m.Id::parse(at)),
        ]),
      )
    })
    let written = (what : String) => {
      sent
      .iter()
      .filter(s => kind_of(s.sql) == Write && s.sql.contains("\"\{what}\""))
      .map(s => s.sql)
      .collect()
    }
    assert_false(written("Panel").is_empty())
    assert_eq(written("Hall"), [])
    let rows = yard.watched.under.query(
      "SELECT (SELECT count(*) FROM \"Panel\" WHERE \"height\" = 1), (SELECT \"total\" FROM \"Hall\")",
      [],
    )
    assert_eq(rows[0].get_at(0), Some(Int(many.to_int64())))
    assert_eq(rows[0].get_at(1), Some(Int(many.to_int64())))
    yard.watched.under.close()
  }
}
