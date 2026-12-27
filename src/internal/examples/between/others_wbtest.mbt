// The ways to be let in that go by rows of other tables, by the row above his own, and by what he knows.

///|
/// It bars a spot for a guest while it burns, and may be moved to another.
struct Bar {
  spot : @m.Field[Bar, @m.Points[Spot], @m.Mutable]
  guest : @m.Field[Bar, @m.Id[Guest], @m.Link]
  burns : @m.Field[Bar, Bool, @m.Mutable]
}

///|
let bar_pen : @m.Pen[Bar] = @m.pen(@m.name("Bar"), c => {
  spot: c.mutable("spot_id", @m.points_to(spot.name, why="it is moved about")),
  guest: c.refers("guest_id", guest.name),
  burns: c.mutable("burns", @m.bool),
})

///|
let bar : @m.Entity[Bar] = bar_pen.entity()

///|
struct Ticket {
  pin : @m.Field[Ticket, @m.Secret[String], @m.Mutable]
}

///|
let ticket_pen : @m.Pen[Ticket] = @m.pen(@m.name("Ticket"), c => {
  pin: c.mutable("pin", @m.secret(@m.text(least=4, most=8))),
})

///|
let ticket : @m.Entity[Ticket] = ticket_pen.entity()

///|
struct Host {
  fire : @m.Field[Host, @m.Id[Fire], @m.Link]
}

///|
let host_pen : @m.Pen[Host] = @m.pen(@m.name("Host"), c => {
  fire: c.refers("fire_id", fire.name),
})

///|
let host : @m.Entity[Host] = host_pen.entity()

///|
/// Somebody who comes for a host.
struct Helper {
  host : @m.Field[Helper, @m.Id[Host], @m.Link]
}

///|
let helper_pen : @m.Pen[Helper] = @m.pen(@m.name("Helper"), c => {
  host: c.refers("host_id", host.name),
})

///|
let helper : @m.Entity[Helper] = helper_pen.entity()

///|
let whose_fire_is_out : @m.Who[Host] = @m.callers(
  "whose_fire_is_out",
  of=host,
  live=me => [(me[host.f.fire.then(fire.f.on)].negate(), dark)],
)

///|
let helps : @m.Who[Helper] = @m.acting(
  "helps",
  of=helper,
  through=helper.f.host,
  as_=whose_fire_is_out,
  live=_ => [],
)

///|
struct Sets_up {
  spot : @m.Field[Sets_up, @m.Id[Spot], @m.Told]
  guest : @m.Field[Sets_up, @m.Id[Guest], @m.Told]
  fire : @m.Field[Sets_up, @m.Id[Fire], @m.Told]
  pin : @m.Field[Sets_up, @m.Secret[String], @m.Told]
  bars : @m.Appends[Sets_up, Bar]
  tickets : @m.Appends[Sets_up, Ticket]
  hosts : @m.Appends[Sets_up, Host]
  helpers : @m.Appends[Sets_up, Helper]
}

///|
let sets_up : @m.Interaction[Sets_up, Unit, @m.System] = @m.interaction(
  "SetsUp",
  who=@m.system,
  outcome=@m.done(),
  i => {
    spot: i.arg_id("spot_id", spot.name, any()),
    guest: i.arg_id("guest_id", guest.name, any()),
    pin: i.arg("pin", @m.secret(@m.text(least=4, most=8))),
    bars: i.appends(bar),
    tickets: i.appends(ticket),
    fire: i.arg_id("fire_id", fire.name, any()),
    hosts: i.appends(host),
    helpers: i.appends(helper),
  },
  decide=(ctx, args, i) => {
    let for_whom = host_pen.numbered(ctx, i.hosts, [
      host.f.fire.to(args[i.fire]),
    ])
    [
      for_whom.row(),
      bar_pen.row(i.bars, [
        bar.f.spot.to(args[i.spot].pointer()),
        bar.f.guest.to(args[i.guest]),
        bar.f.burns.to(true),
      ]),
      ticket_pen.row(i.tickets, [ticket.f.pin.to(args[i.pin])]),
      helper_pen.row(i.helpers, [helper.f.host.to(for_whom.id())]),
    ]
  },
)

///|
struct Moves {
  hall : @m.Field[Moves, @m.Id[Hall], @m.Told]
  bar : @m.Field[Moves, @m.Id[Bar], @m.Told]
  spot : @m.Field[Moves, @m.Id[Spot], @m.Told]
  ticket : @m.Field[Moves, @m.Id[Ticket], @m.Told]
  pin : @m.Field[Moves, @m.Secret[String], @m.Told]
  burns : @m.Field[Moves, Bool, @m.Told]
  nr : @m.Field[Moves, Int64, @m.Told]
}

///|
/// All that others may do to a bar and to a ticket, and the number of the hall with it.
let moves : @m.Interaction[Moves, Unit, @m.System] = @m.interaction(
  "Moves",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, any()),
    bar: i.arg_id("bar_id", bar.name, any()),
    spot: i.arg_id("spot_id", spot.name, any()),
    ticket: i.arg_id("ticket_id", ticket.name, any()),
    pin: i.arg("pin", @m.secret(@m.text(least=4, most=8))),
    burns: i.arg("burns", @m.bool),
    nr: i.arg("nr", @m.int),
  },
)

///|
struct Bars {
  hall : @m.Field[Bars, @m.Id[Hall], @m.Told]
  bar : @m.Field[Bars, @m.Id[Bar], @m.Told]
  spot : @m.Field[Bars, @m.Id[Spot], @m.Told]
  guest : @m.Field[Bars, @m.Id[Guest], @m.Told]
}

///|
fn bars_items(i : @m.Asks[Bars, @m.System]) -> Bars {
  {
    hall: i.arg_id("hall_id", hall.name, any()),
    bar: i.arg_id("bar_id", bar.name, any()),
    spot: i.arg_id("spot_id", spot.name, any()),
    guest: i.arg_id("guest_id", guest.name, any()),
  }
}

///|
let takes_down : @m.Interaction[Bars, Unit, @m.System] = @m.interaction(
  "TakesDown",
  who=@m.system,
  outcome=@m.done(),
  bars_items,
)

///|
struct Puts_one_up {
  hall : @m.Field[Puts_one_up, @m.Id[Hall], @m.Told]
  spot : @m.Field[Puts_one_up, @m.Id[Spot], @m.Told]
  guest : @m.Field[Puts_one_up, @m.Id[Guest], @m.Told]
}

///|
let puts_one_up : @m.Interaction[Puts_one_up, Unit, @m.System] = @m.interaction(
  "PutsOneUp",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, any()),
    spot: i.arg_id("spot_id", spot.name, any()),
    guest: i.arg_id("guest_id", guest.name, any()),
  },
)

///|
fn wires_of_others(w : @m.Wiring) -> Unit {
  w.when_asked(moves, (i, _) => {
    [
      @m.at(bar, e => @m.by_id(e[i.bar], missing=@m.refuse(not_found)), (x, e) => {
        @m.always(
          bar_pen.apply(x.set(bar.f.burns, e[i.burns]), more=[
            x.set(bar.f.spot, e[i.spot].pointer()),
          ]),
        )
      }),
      @m.at(ticket, e => @m.by_id(e[i.ticket], missing=@m.refuse(not_found)), (
        x,
        e,
      ) => @m.always(ticket_pen.apply(x.set(ticket.f.pin, e[i.pin])))),
      @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (x, e) => {
        @m.always(hall_pen.apply(x.set(hall.f.nr, e[i.nr])))
      }),
    ]
  })
  w.when_asked(takes_down, (i, _) => {
    [
      @m.at(bar, e => @m.by_id(e[i.bar], missing=@m.refuse(not_found)), (x, _) => {
        @m.always(bar_pen.apply(x.remove()))
      }),
      @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (x, _) => {
        @m.always(hall_pen.apply(x.set(hall.f.nr, @m.lit(1L))))
      }),
    ]
  })
  w.when_asked(puts_one_up, (i, _) => {
    [
      @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (x, e) => {
        @m.always(
          hall_pen.apply(x.set(hall.f.nr, @m.lit(0L)), more=[
            bar_pen.born(_ => {
              [
                bar.f.spot.from(e[i.spot].pointer()),
                bar.f.guest.from(e[i.guest]),
                bar.f.burns.to(true),
              ]
            }),
          ]),
        )
      }),
    ]
  })
}

///|
let in_by_no_bar : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNoBar",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s.has(bar, b => b[bar.f.spot].points_at(s.id()) & b[bar.f.burns]).negate()
    }).on_its_own(why="any")
  },
)

///|
let in_by_no_bar_for_him : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNoBarForHim",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s
      .has(bar, b => {
        b[bar.f.guest].equals(me.id()) &
        b[bar.f.spot].points_at(s.id()) &
        b[bar.f.burns]
      })
      .negate()
    }).on_its_own(why="any")
  },
)

///|
let in_by_never : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNever",
  who=anybody,
  spot_is=() => {
    @m.anyones()
    .never_mine((s, me) => {
      s.has(bar, b => {
        b[bar.f.guest].equals(me.id()) &
        b[bar.f.spot].points_at(s.id()) &
        b[bar.f.burns]
      })
    })
    .on_its_own(why="any")
  },
)

///|
let in_by_a_bar : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByABar",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s.has(bar, b => {
        b[bar.f.guest].equals(me.id()) &
        b[bar.f.spot].points_at(s.id()) &
        b[bar.f.burns].negate()
      })
    }).on_its_own(why="any")
  },
)

///|
let in_for_a_host : @m.Interaction[Enters, Unit, Helper] = enters(
  "InForAHost",
  who=helps,
)

///|
struct Shows {
  hall : @m.Field[Shows, @m.Id[Hall], @m.Told]
  pin : @m.Field[Shows, @m.Secret[String], @m.Told]
  ticket : @m.Field[Shows, @m.Id[Ticket], @m.Told]
  halls : @m.Protects[Shows, Hall]
  says : @m.Appends[Shows, Said]
}

///|
let in_by_pin : @m.Interaction[Shows, Unit, @m.Anyone] = @m.interaction(
  "InByPin",
  who=@m.anyone,
  outcome=@m.done(),
  i => {
    let pin = i.arg("pin", @m.secret(@m.text(least=4, most=8)))
    {
      hall: i.arg_id("hall_id", hall.name, @m.anyones().on_its_own(why="any")),
      pin,
      ticket: i.arg_id("ticket_id", ticket.name, @m.by_code(ticket.f.pin, pin)),
      halls: i.protects(hall, h => [h.nr.col()]),
      says: i.appends(said),
    }
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.halls, args[i.hall]) is Some(h) else { return [] }
    [
      said_pen.row(i.says, [
        said.f.hall.to(args[i.hall]),
        said.f.n.to(h[hall.f.nr]),
      ]),
    ]
  },
)

///|
let others : @m.Module = @m.module_(
  "others",
  [
    lamp.part(),
    fire.part(),
    hall.part(),
    spot.part(),
    said.part(),
    guest.part(),
    block.part(),
    bar.part(),
    ticket.part(),
    host.part(),
    helper.part(),
    lays.part(),
    invites.part(),
    sets.part(),
    sets_up.part(),
    moves.part(),
    takes_down.part(),
    puts_one_up.part(),
    ..[in_by_no_bar, in_by_no_bar_for_him, in_by_never, in_by_a_bar].map(w => {
      w.part()
    }),
    in_for_a_host.part(),
    in_by_pin.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    looked_up(w)
    wires_of_sets(w)
    wires_of_others(w)
  },
)

///|
/// A hall with a spot, a guest with its fire, a bar before the spot that burns, a ticket, and a helper.
async fn Yard::set_up(self : Yard) -> Ids {
  let ids = self.hall(2)
  let more = (outcome : @run.Outcome) => {
    for entity, all in ids_of(outcome) {
      ids[entity] = all
    }
  }
  more(
    self.does(invites, [
      invites.f.spot.to(id(ids, "Spot")),
      invites.f.fire.to(id(ids, "Fire")),
    ]),
  )
  more(
    self.does(sets_up, [
      sets_up.f.spot.to(id(ids, "Spot")),
      sets_up.f.guest.to(id(ids, "Guest")),
      sets_up.f.fire.to(id(ids, "Fire")),
      sets_up.f.pin.to(@m.Secret::of("wrong")),
    ]),
  )
  ids
}

///|
async fn Yard::moves(
  self : Yard,
  ids : Ids,
  nr : Int64,
  burns~ : Bool = true,
  spot~ : Int32 = 0,
  pin~ : String = "wrong",
) -> Unit {
  ignore(
    self.does(moves, [
      moves.f.hall.to(id(ids, "Hall")),
      moves.f.bar.to(id(ids, "Bar")),
      moves.f.spot.to(id(ids, "Spot", n=spot)),
      moves.f.ticket.to(id(ids, "Ticket")),
      moves.f.pin.to(@m.Secret::of(pin)),
      moves.f.burns.to(burns),
      moves.f.nr.to(nr),
    ]),
  )
}

///|
/// With this he is let in, and with that he no longer is.
fn between_others(
  by : @m.Interaction[Enters, Unit, Guest],
  how : String,
  opens : async (Yard, Ids) -> Unit,
  shuts : async (Yard, Ids) -> Unit,
) -> Scene {
  {
    ..let_in(by),
    name: "\{by.name}, \{how}",
    lays: yard => yard.set_up(),
    first: opens,
    second: shuts,
  }
}

///|
/// All that can be done to a bar: it is lit and put out, moved to another spot and back, taken down and another
/// put up.
fn barred(by : @m.Interaction[Enters, Unit, Guest]) -> Array[Scene] {
  [
    between_others(by, "lit", (yard, ids) => yard.moves(ids, 1L, burns=false), (
      yard,
      ids,
    ) => yard.moves(ids, 0L)),
    between_others(by, "moved", (yard, ids) => yard.moves(ids, 1L, spot=1), (
      yard,
      ids,
    ) => yard.moves(ids, 0L)),
    between_others(
      by,
      "another",
      async fn(yard, ids) {
        ignore(
          yard.does(takes_down, [
            takes_down.f.hall.to(id(ids, "Hall")),
            takes_down.f.bar.to(id(ids, "Bar")),
            takes_down.f.spot.to(id(ids, "Spot")),
            takes_down.f.guest.to(id(ids, "Guest")),
          ]),
        )
      },
      async fn(yard, ids) {
        ignore(
          yard.does(puts_one_up, [
            puts_one_up.f.hall.to(id(ids, "Hall")),
            puts_one_up.f.spot.to(id(ids, "Spot")),
            puts_one_up.f.guest.to(id(ids, "Guest")),
          ]),
        )
      },
    ),
  ]
}

///|
/// The same where there has to be one, for him and before that spot, that is out.
let let_in_by_a_bar : Array[Scene] = [
  between_others(
    in_by_a_bar,
    "lit",
    (yard, ids) => yard.moves(ids, 1L, burns=false),
    (yard, ids) => yard.moves(ids, 0L),
  ),
  between_others(
    in_by_a_bar,
    "moved",
    (yard, ids) => yard.moves(ids, 1L, burns=false),
    (yard, ids) => yard.moves(ids, 0L, burns=false, spot=1),
  ),
]

///|
let for_a_host : Scene = {
  ..let_in(in_by_himself),
  name: in_for_a_host.name,
  lays: async fn(yard) {
    let ids = yard.set_up()
    yard.sets(ids, true)
    ids
  },
  looks: async fn(yard, ids) {
    let him = yard.door.signed_in(
      whose_fire_is_out,
      id(ids, "Host"),
      until=@m.at_ms(4_000_000_000_000L),
    )
    ignore(
      yard.does_as(him.acting(helps, id(ids, "Helper")), in_for_a_host, [
        in_for_a_host.f.hall.to(id(ids, "Hall")),
        in_for_a_host.f.fire.to(id(ids, "Fire")),
        in_for_a_host.f.spot.to(id(ids, "Spot")),
      ]),
    )
  },
}

///|
let with_a_pin : Scene = {
  ..let_in(in_by_himself),
  name: in_by_pin.name,
  lays: yard => yard.set_up(),
  looks: async fn(yard, ids) {
    let him = yard.door.visitor(until=@m.at_ms(4_000_000_000_000L), claims=[])
    ignore(
      yard.does_as(him, in_by_pin, [
        in_by_pin.f.hall.to(id(ids, "Hall")),
        in_by_pin.f.pin.to(@m.Secret::of("right")),
        in_by_pin.f.ticket.to(id(ids, "Ticket")),
      ]),
    )
  },
  first: (yard, ids) => yard.moves(ids, 1L, pin="right"),
  second: (yard, ids) => yard.moves(ids, 0L),
}

///|
async test "whoever is let in by rows of other tables, or by what he knows, is let in at the moment he decides by" {
  go_through(
    "other ways in",
    others,
    [
      ..[in_by_no_bar, in_by_no_bar_for_him, in_by_never].map(barred).flatten(),
      ..let_in_by_a_bar,
      for_a_host,
      with_a_pin,
    ],
  )
}
