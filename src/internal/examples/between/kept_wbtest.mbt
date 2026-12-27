// The ways to go by which rows there are: by a key, by there being none yet, by their order, by a door, by what they
// take of one another, and by what is kept of them all. A court is lit by a lamp or by a fire, and has two seats that
// change places: at any moment one is in front, up, of the first rank and next to what is on, and the other is not.

///|
struct Court {
  lamp : @m.Field[Court, @m.Id[Lamp], @m.Link]
  fire : @m.Field[Court, @m.Id[Fire], @m.Link]
  ups : @m.Field[Court, Int64, @m.Derived]
  ranks : @m.Field[Court, Int64, @m.Derived]
  best : @m.Field[Court, Int64?, @m.Derived]
}

///|
let court_pen : @m.Pen[Court] = @m.pen(@m.name("Court"), c => {
  lamp: c.refers("lamp_id", lamp.name),
  fire: c.refers("fire_id", fire.name),
  ups: c.derived("ups", @m.int),
  ranks: c.derived("ranks", @m.int),
  best: c.derived("best", @m.opt(@m.int)),
})

///|
let court : @m.Entity[Court] = court_pen.entity()

///|
struct Seat {
  court : @m.Field[Seat, @m.Id[Court], @m.Link]
  name : @m.Field[Seat, String, @m.Mutable]
  up : @m.Field[Seat, Bool, @m.Mutable]
  rank : @m.Field[Seat, Int64, @m.Mutable]
  seen : @m.Field[Seat, Int64, @m.Mutable]
}

///|
let seat_pen : @m.Pen[Seat] = @m.pen(
  @m.name("Seat"),
  c => {
    court: c.refers("court_id", court.name),
    name: c.mutable("name", @m.text(least=1, most=10)),
    up: c.mutable("up", @m.bool),
    rank: c.mutable("rank", @m.int),
    seen: c.mutable("seen", @m.int),
  },
  keys=c => [@m.key([c.court.col(), c.name.col()], or_refuse=taken)],
)

///|
let seat : @m.Entity[Seat] = seat_pen.entity()

///|
/// It is held for a time in a court. No two are at once.
struct Stay {
  court : @m.Field[Stay, @m.Id[Court], @m.Link]
  from : @m.Field[Stay, Int64, @m.Mutable]
  until : @m.Field[Stay, Int64, @m.Mutable]
}

///|
let crowded : @m.Refusal = @m.refusal("crowded")

///|
let stay_pen : @m.Pen[Stay] = @m.pen(
  @m.name("Stay"),
  c => {
    court: c.refers("court_id", court.name),
    from: c.mutable("from", @m.int),
    until: c.mutable("until", @m.int),
  },
  apart=c => {
    [
      @m.no_overlap(
        [c.court.col()],
        from=c.from,
        until=c.until,
        or_refuse=crowded,
      ),
    ]
  },
)

///|
let stay : @m.Entity[Stay] = stay_pen.entity()

///|
/// It goes off once for its moment, as long as something is on.
struct Bell {
  court : @m.Field[Bell, @m.Id[Court], @m.Link]
  lamp : @m.Field[Bell, @m.Id[Lamp], @m.Link]
  fire : @m.Field[Bell, @m.Id[Fire], @m.Link]
  at : @m.Field[Bell, @m.Time, @m.Mutable]
  rung : @m.Field[Bell, Int64, @m.Mutable]
  heard : @m.Field[Bell, Int64, @m.Mutable]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  court: c.refers("court_id", court.name),
  lamp: c.refers("lamp_id", lamp.name),
  fire: c.refers("fire_id", fire.name),
  at: c.mutable("at", @m.time),
  rung: c.mutable("rung", @m.int),
  heard: c.mutable("heard", @m.int),
})

///|
let bell : @m.Entity[Bell] = bell_pen.entity()

///|
let rings : @m.Timer[Bell] = @m.timer("Rings", of=bell, at=b => b.at, while_=b => {
  b[bell.f.lamp.then(lamp.f.on)] | b[bell.f.fire.then(fire.f.on)]
})

///|
/// Its moment, before any clock here begins.
let its_moment : Int64 = 1_749_999_999_000L

///|
/// What somebody has found in a court.
struct Note {
  court : @m.Field[Note, @m.Id[Court], @m.Link]
  n : @m.Field[Note, Int64, @m.Fixed]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  court: c.refers("court_id", court.name),
  n: c.col("n", @m.int),
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
struct Founds {
  lamps : @m.Appends[Founds, Lamp]
  fires : @m.Appends[Founds, Fire]
  courts : @m.Appends[Founds, Court]
  seats : @m.Appends[Founds, Seat]
  stays : @m.Appends[Founds, Stay]
  bells : @m.Appends[Founds, Bell]
}

///|
/// A court with its lamp lit, two seats of which the first is in front, and one who stays from 0 to 10.
let founds : @m.Interaction[Founds, Unit, @m.System] = @m.interaction(
  "Founds",
  who=@m.system,
  outcome=@m.done(),
  i => {
    lamps: i.appends(lamp),
    fires: i.appends(fire),
    courts: i.appends(court),
    seats: i.appends(seat),
    stays: i.appends(stay),
    bells: i.appends(bell),
  },
  decide=(ctx, _, i) => {
    let l = lamp_pen.numbered(ctx, i.lamps, [lamp.f.on.to(true)])
    let f = fire_pen.numbered(ctx, i.fires, [fire.f.on.to(false)])
    let c = court_pen.numbered(ctx, i.courts, [
      court.f.lamp.to(l.id()),
      court.f.fire.to(f.id()),
    ])
    let s = (n : Int64) => {
      seat_pen.row(i.seats, [
        seat.f.court.to(c.id()),
        seat.f.name.to(if n == 1L { "front" } else { "back" }),
        seat.f.up.to(n == 1L),
        seat.f.rank.to(n),
        seat.f.seen.to(0L),
      ])
    }
    [
      l.row(),
      f.row(),
      c.row(),
      s(1L),
      s(2L),
      stay_pen.row(i.stays, [
        stay.f.court.to(c.id()),
        stay.f.from.to(0L),
        stay.f.until.to(10L),
      ]),
      bell_pen.row(i.bells, [
        bell.f.court.to(c.id()),
        bell.f.lamp.to(l.id()),
        bell.f.fire.to(f.id()),
        bell.f.at.to(@m.at_ms(its_moment)),
        bell.f.rung.to(0L),
        bell.f.heard.to(0L),
      ]),
    ]
  },
)

///|
struct Trades {
  lamp : @m.Field[Trades, @m.Id[Lamp], @m.Told]
  fire : @m.Field[Trades, @m.Id[Fire], @m.Told]
  one : @m.Field[Trades, @m.Id[Seat], @m.Told]
  two : @m.Field[Trades, @m.Id[Seat], @m.Told]
}

///|
/// All of it is turned: what is on, and which of the seats is which.
let trades : @m.Interaction[Trades, Unit, @m.System] = @m.interaction(
  "Trades",
  who=@m.system,
  outcome=@m.done(),
  i => {
    lamp: i.arg_id("lamp_id", lamp.name, @m.anyones()),
    fire: i.arg_id("fire_id", fire.name, any()),
    one: i.arg_id("one_id", seat.name, any()),
    two: i.arg_id("two_id", seat.name, any()),
  },
)

///|
fn traded(i : Trades) -> Array[@m.Step[Trades]] {
  let swapped = (
    id : (Trades) -> @m.Field[Trades, @m.Id[Seat], @m.Told],
    place : Int32,
  ) => {
    @m.at(seat, e => @m.by_id(e[id(i)], missing=@m.refuse(not_found)), (x, _) => {
      seat_pen.in_turn(
        place~,
        @m.always(
          seat_pen.apply(
            x.set(
              seat.f.name,
              @m.choose(
                x[seat.f.name].equals(@m.lit("front")),
                @m.lit("back"),
                @m.lit("front"),
              ),
            ),
            more=[
              x.set(seat.f.up, x[seat.f.up].negate()),
              x.set(seat.f.rank, @m.lit(3L) - x[seat.f.rank]),
            ],
          ),
        ),
      )
    })
  }
  [
    @m.at(lamp, e => @m.by_id(e[i.lamp], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(lamp_pen.apply(x.set(lamp.f.on, x[lamp.f.on].negate())))
    }),
    @m.at(fire, e => @m.by_id(e[i.fire], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(fire_pen.apply(x.set(fire.f.on, x[fire.f.on].negate())))
    }),
    swapped(i => i.one, 1),
    swapped(i => i.two, 2),
  ]
}

///|
struct InCourt {
  court : @m.Field[InCourt, @m.Id[Court], @m.Told]
}

///|
/// An interaction about a court, and the rules that are done when it is asked.
struct Kept {
  asks : @m.Interaction[InCourt, Unit, @m.System]
  does : (InCourt) -> Array[@m.Step[InCourt]]
}

///|
fn kept(name : String, does : (InCourt) -> Array[@m.Step[InCourt]]) -> Kept {
  let asks : @m.Interaction[InCourt, Unit, @m.System] = @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => { court: i.arg_id("court_id", court.name, @m.anyones()), },
  )
  { asks, does, }
}

///|
/// What this seat is: 101 for the one in front.
fn[V] what_it_is(x : @m.Host[Seat, V]) -> @m.Expr[Seat, V, Int64] {
  x[seat.f.rank] + @m.choose(x[seat.f.up], @m.lit(100L), @m.lit(0L))
}

///|
/// By the key somebody has at any moment, though not always the same.
let by_its_key : Kept = kept("ByItsKey", i => {
  [
    @m.at(
      seat,
      e => {
        @m.by_key(
          [
            seat.f.court.matches(e[i.court]),
            seat.f.name.matches(@m.lit("front")),
          ],
          missing=@m.refuse(not_found),
        )
      },
      (x, _) => {
        @m.always(
          note_pen.births(_ => {
            [note.f.court.from(x[seat.f.court]), note.f.n.from(what_it_is(x))]
          }),
        )
      },
    ),
  ]
})

///|
/// One that is only made where there is none, and there is one.
let or_made : Kept = kept("OrMade", i => {
  [
    @m.at(
      seat,
      e => {
        seat_pen.or_born(
          [
            seat.f.court.matches(e[i.court]),
            seat.f.name.matches(@m.lit("front")),
          ],
          [
            seat.f.up.from(@m.lit(false)),
            seat.f.rank.from(@m.lit(9L)),
            seat.f.seen.from(@m.lit(0L)),
          ],
        )
      },
      (x, _) => {
        @m.always(
          seat_pen.apply(x.set(seat.f.seen, x[seat.f.seen] + what_it_is(x))),
        )
      },
    ),
  ]
})

///|
/// Another by a key that somebody has, or has given up.
let taken_key : Kept = kept("TakenKey", i => {
  [
    @m.at(court, e => @m.by_id(e[i.court], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(
        seat_pen.births(_ => {
          [
            seat.f.court.from(x.id()),
            seat.f.name.from(@m.lit("front")),
            seat.f.up.from(@m.lit(false)),
            seat.f.rank.from(@m.lit(3L)),
            seat.f.seen.from(@m.lit(0L)),
          ]
        }),
      )
    }),
  ]
})

///|
/// Through all that are up, in the order of their ranks.
let in_turn_of_ranks : Kept = kept("InTurnOfRanks", i => {
  [
    @m.each(
      seat,
      within=seat.f.court,
      of=e => e[i.court],
      missing=not_found,
      where_=(s, _) => s[seat.f.up],
      through=seat_pen.rows_in_turn(by=[seat.f.rank.rising()]),
      (x, _) => {
        @m.always(
          seat_pen.apply(x.set(seat.f.seen, x[seat.f.seen] + what_it_is(x))),
        )
      },
    ),
  ]
})

///|
/// Goes through all that are up and shuts the door behind them. It is shut while neither the lamp nor the fire is on,
/// so nobody ever finds it shut who comes in later: see `one_more_seat`.
let by_a_door : Kept = kept("ByADoor", i => {
  [
    @m.each(
      seat,
      within=seat.f.court,
      of=e => e[i.court],
      missing=not_found,
      where_=(s, _) => s[seat.f.up],
      door=@m.closed(
        (c, _) => {
          c[court.f.lamp.then(lamp.f.on)].negate() &
          c[court.f.fire.then(fire.f.on)].negate()
        },
        or_refuse=dark,
      ),
      (x, _) => {
        @m.always(
          seat_pen.apply(x.set(seat.f.seen, x[seat.f.seen] + what_it_is(x))),
        )
      },
    ),
  ]
})

///|
/// By what is kept of all the seats of a court: how many are up, what their ranks come to, and which is first.
let by_totals : Kept = kept("ByTotals", i => {
  [
    @m.at(court, e => @m.by_id(e[i.court], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(
        note_pen.births(_ => {
          [
            note.f.court.from(x.id()),
            note.f.n.from(
              @m.choose(
                x[court.f.ups].equals(@m.lit(1L)),
                @m.lit(100L),
                @m.lit(0L),
              ) +
              @m.choose(
                x[court.f.best].or(@m.lit(9L)).equals(@m.lit(1L)),
                @m.lit(10L),
                @m.lit(0L),
              ) +
              x[court.f.ranks],
            ),
          ]
        }),
      )
    }),
  ]
})

///|
/// One more seat, that is up and before all others, while the others change places: what is kept of them all has to
/// come to what there is.
let one_more_seat : Kept = kept("OneMoreSeat", i => {
  [
    @m.at(court, e => @m.by_id(e[i.court], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(
        seat_pen.births(_ => {
          [
            seat.f.court.from(x.id()),
            seat.f.name.from(@m.lit("third")),
            seat.f.up.from(@m.lit(true)),
            seat.f.rank.from(@m.lit(0L)),
            seat.f.seen.from(@m.lit(0L)),
          ]
        }),
      )
    }),
  ]
})

///|
/// Somebody who comes to stay while another does, or once he does not any more.
let comes_to_stay : Kept = kept("ComesToStay", i => {
  [
    @m.at(court, e => @m.by_id(e[i.court], missing=@m.refuse(not_found)), (x, _) => {
      @m.always(
        stay_pen.births(_ => {
          [
            stay.f.court.from(x.id()),
            stay.f.from.from(@m.lit(5L)),
            stay.f.until.from(@m.lit(6L)),
          ]
        }),
      )
    }),
  ]
})

///|
struct Hears {
  bell : @m.Field[Hears, @m.Id[Bell], @m.Told]
}

///|
/// Something else of the bell is changed: it still has gone off for its moment.
let hears : @m.Interaction[Hears, Unit, @m.System] = @m.interaction(
  "Hears",
  who=@m.system,
  outcome=@m.done(),
  i => { bell: i.arg_id("bell_id", bell.name, @m.anyones()), },
)

///|
struct Renames {
  seat : @m.Field[Renames, @m.Id[Seat], @m.Told]
  name : @m.Field[Renames, String, @m.Told]
}

///|
let renames : @m.Interaction[Renames, Unit, @m.System] = @m.interaction(
  "Renames",
  who=@m.system,
  outcome=@m.done(),
  i => {
    seat: i.arg_id("seat_id", seat.name, @m.anyones()),
    name: i.arg("name", @m.text(least=1, most=10)),
  },
)

///|
struct Shifts {
  stay : @m.Field[Shifts, @m.Id[Stay], @m.Told]
  from : @m.Field[Shifts, Int64, @m.Told]
}

///|
/// It is moved to ten from there on.
let shifts : @m.Interaction[Shifts, Unit, @m.System] = @m.interaction(
  "Shifts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    stay: i.arg_id("stay_id", stay.name, @m.anyones()),
    from: i.arg("from", @m.int),
  },
)

///|
let all_kept : Array[Kept] = [
  by_its_key, or_made, taken_key, in_turn_of_ranks, by_a_door, by_totals, one_more_seat,
  comes_to_stay,
]

///|
let courts : @m.Module = @m.module_(
  "courts",
  [
    lamp.part(),
    fire.part(),
    court.part(),
    seat.part(),
    stay.part(),
    note.part(),
    bell.part(),
    rings.part(),
    hears.part(),
    founds.part(),
    trades.part(),
    shifts.part(),
    renames.part(),
    ..all_kept.map(k => k.asks.part()),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    let by = seat.f.court
    w.compute(court.f.ups, @m.count(seat, by~, where_=s => s[seat.f.up]))
    w.compute(court.f.ranks, @m.sum(seat, by~, value=s => s[seat.f.rank]))
    w.compute(
      court.f.best,
      @m.earliest(
        seat,
        by~,
        value=s => s[seat.f.rank],
        order=s => s[seat.f.rank],
        where_=s => s[seat.f.up],
      ),
    )
    w.when_asked(trades, (i, _) => traded(i))
    w.on(rings.due(), [
      @m.at(bell, _ => @m.own_row(), (x, _) => {
        @m.always(
          bell_pen.apply(x.set(bell.f.rung, x[bell.f.rung] + @m.lit(1L))),
        )
      }),
    ])
    w.when_asked(hears, (i, _) => {
      [
        @m.at(bell, e => @m.by_id(e[i.bell], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => {
          @m.always(
            bell_pen.apply(x.set(bell.f.heard, x[bell.f.heard] + @m.lit(1L))),
          )
        }),
      ]
    })
    w.when_asked(renames, (i, _) => {
      [
        @m.at(seat, e => @m.by_id(e[i.seat], missing=@m.refuse(not_found)), (
          x,
          e,
        ) => @m.always(seat_pen.apply(x.set(seat.f.name, e[i.name])))),
      ]
    })
    w.when_asked(shifts, (i, _) => {
      [
        @m.at(stay, e => @m.by_id(e[i.stay], missing=@m.refuse(not_found)), (
          x,
          e,
        ) => {
          @m.always(
            stay_pen.apply(x.set(stay.f.from, e[i.from]), more=[
              x.set(stay.f.until, e[i.from] + @m.lit(10L)),
            ]),
          )
        }),
      ]
    })
    for k in all_kept {
      w.when_asked(k.asks, (i, _) => (k.does)(i))
    }
  },
)

///|
/// All that is there of a court; what is kept of its seats stands beside what they come to.
fn sees_in_court(ids : Ids) -> String {
  let id = ids["Court"][0]
  let of = "FROM \"Seat\" WHERE \"court_id\" = '\{id}'"
  "SELECT 'noted ' || coalesce((SELECT string_agg(\"n\"::text, ' ') FROM \"Note\" WHERE \"court_id\" = '\{id}'), 'nothing') || ', seats ' || (SELECT string_agg(\"name\" || ' ' || \"rank\" || ' seen ' || \"seen\", ', ' ORDER BY \"rank\") \{of}) || ', staying ' || (SELECT string_agg(\"from\"::text, ' ' ORDER BY \"from\") FROM \"Stay\" WHERE \"court_id\" = '\{id}') || CASE WHEN \"ups\" = (SELECT count(*) \{of} AND \"up\") AND \"ranks\" = (SELECT sum(\"rank\") \{of}) AND \"best\" = (SELECT min(\"rank\") \{of} AND \"up\") THEN '' ELSE ', KEPT WRONG' END FROM \"Court\" WHERE \"id\" = '\{id}'"
}

///|
fn in_court(
  by : Kept,
  first : async (Yard, Ids) -> Unit,
  second : async (Yard, Ids) -> Unit,
) -> Scene {
  {
    name: by.asks.name,
    lays: async fn(yard) { yard.does(founds, []) |> ids_of },
    looks: (yard, ids) => {
      ignore(yard.does(by.asks, [by.asks.f.court.to(id(ids, "Court"))]))
    },
    first,
    second,
    sees: sees_in_court,
  }
}

///|
async fn Yard::trade(self : Yard, ids : Ids) -> Unit {
  ignore(
    self.does(trades, [
      trades.f.lamp.to(id(ids, "Lamp")),
      trades.f.fire.to(id(ids, "Fire")),
      trades.f.one.to(id(ids, "Seat")),
      trades.f.two.to(id(ids, "Seat", n=1)),
    ]),
  )
}

///|
async fn Yard::shifts_to(self : Yard, ids : Ids, from : Int64) -> Unit {
  ignore(
    self.does(shifts, [
      shifts.f.stay.to(id(ids, "Stay")),
      shifts.f.from.to(from),
    ]),
  )
}

///|
async fn Yard::rename(self : Yard, ids : Ids, name : String) -> Unit {
  ignore(
    self.does(renames, [
      renames.f.seat.to(id(ids, "Seat")),
      renames.f.name.to(name),
    ]),
  )
}

///|
/// It has gone off, and something else of it is changed while what it waits by is turned.
let still_gone_off : Scene = {
  name: "StillGoneOff",
  lays: async fn(yard) {
    let ids = yard.does(founds, []) |> ids_of
    ignore(
      @engine.dispatch(
        yard.engine,
        Due(
          timer="Rings",
          host={ entity: "Bell", id: ids["Bell"][0], },
          at=its_moment,
        ),
      ),
    )
    ids
  },
  looks: (yard, ids) => {
    ignore(yard.does(hears, [hears.f.bell.to(id(ids, "Bell"))]))
  },
  first: Yard::trade,
  second: Yard::trade,
  sees: ids => {
    "SELECT 'rung ' || \"rung\" || ', heard ' || \"heard\" || CASE WHEN \{@names.fired("Rings")} IS NULL THEN ', IT WOULD GO OFF AGAIN' ELSE '' END FROM \"Bell\" WHERE \"id\" = '\{ids["Bell"][0]}'"
  },
}

///|
let kept_scenes : Array[Scene] = [
  ..[by_its_key, or_made, in_turn_of_ranks, by_totals, one_more_seat].map(k => {
    in_court(k, Yard::trade, Yard::trade)
  }),
  in_court(taken_key, (yard, ids) => yard.rename(ids, "gone"), (yard, ids) => {
    yard.rename(ids, "front")
  }),
  in_court(comes_to_stay, (yard, ids) => yard.shifts_to(ids, 40L), (yard, ids) => {
    yard.shifts_to(ids, 0L)
  }),
  still_gone_off,
]

///|
async test "whichever way it goes by which rows there are, it goes by those of one moment" {
  go_through("ways of keeping", courts, kept_scenes)
}
