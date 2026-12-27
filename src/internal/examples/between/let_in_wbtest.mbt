// Whether it may be asked hangs on whether a fire is out, and what is said hangs on the number of the hall: that is 1
// while the fire is out and 0 while it burns. Before the first of the others comes it burns, so nobody can know
// beforehand what the decision will ask for.

///|
/// Who asks: somebody with a fire of his own.
struct Guest {
  fire : @m.Field[Guest, @m.Id[Fire], @m.Link]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  fire: c.refers("fire_id", fire.name),
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
let anybody : @m.Who[Guest] = @m.callers(
  "anybody",
  of=guest,
  never_stops="nobody is ever kept out",
)

///|
let out : @m.Condition[Fire] = @m.condition("out", of=fire, f => {
  f[fire.f.on].negate()
})

///|
/// It stands in the way of a spot while its fire burns.
struct Block {
  spot : @m.Field[Block, @m.Id[Spot], @m.Link]
  fire : @m.Field[Block, @m.Id[Fire], @m.Link]
}

///|
let block_pen : @m.Pen[Block] = @m.pen(@m.name("Block"), c => {
  spot: c.refers("spot_id", spot.name),
  fire: c.refers("fire_id", fire.name),
})

///|
let block : @m.Entity[Block] = block_pen.entity()

///|
struct Invites {
  spot : @m.Field[Invites, @m.Id[Spot], @m.Told]
  fire : @m.Field[Invites, @m.Id[Fire], @m.Told]
  guests : @m.Appends[Invites, Guest]
  blocks : @m.Appends[Invites, Block]
}

///|
let invites : @m.Interaction[Invites, Unit, @m.System] = @m.interaction(
  "Invites",
  who=@m.system,
  outcome=@m.done(),
  i => {
    spot: i.arg_id("spot_id", spot.name, any()),
    fire: i.arg_id("fire_id", fire.name, any()),
    guests: i.appends(guest),
    blocks: i.appends(block),
  },
  decide=(_, args, i) => {
    [
      guest_pen.row(i.guests, [guest.f.fire.to(args[i.fire])]),
      block_pen.row(i.blocks, [
        block.f.spot.to(args[i.spot]),
        block.f.fire.to(args[i.fire]),
      ]),
    ]
  },
)

///|
struct Sets {
  hall : @m.Field[Sets, @m.Id[Hall], @m.Told]
  fire : @m.Field[Sets, @m.Id[Fire], @m.Told]
  on : @m.Field[Sets, Bool, @m.Told]
  nr : @m.Field[Sets, Int64, @m.Told]
}

///|
let sets : @m.Interaction[Sets, Unit, @m.System] = @m.interaction(
  "Sets",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, any()),
    fire: i.arg_id("fire_id", fire.name, any()),
    on: i.arg("on", @m.bool),
    nr: i.arg("nr", @m.int),
  },
)

///|
struct Enters {
  hall : @m.Field[Enters, @m.Id[Hall], @m.Told]
  fire : @m.Field[Enters, @m.Id[Fire], @m.Told]
  spot : @m.Field[Enters, @m.Id[Spot], @m.Told]
  halls : @m.Protects[Enters, Hall]
  says : @m.Appends[Enters, Said]
}

///|
fn[U] enters(
  name : String,
  who~ : @m.Who[U],
  spot_is~ : () -> @m.Whose[Enters, Spot, U, @m.Told] = () => {
    @m.anyones().on_its_own(why="any")
  },
  checks~ : (Enters) -> Array[@m.Check[Enters]] = _ => [],
  needs~ : (Enters) -> Array[@m.Need[Enters]] = _ => [],
) -> @m.Interaction[Enters, Unit, U] {
  @m.interaction(
    name,
    who~,
    outcome=@m.done(),
    i => {
      hall: i.arg_id("hall_id", hall.name, @m.anyones().on_its_own(why="any")),
      fire: i.arg_id("fire_id", fire.name, @m.anyones().on_its_own(why="any")),
      spot: i.arg_id("spot_id", spot.name, spot_is()),
      halls: i.protects(hall, h => [h.nr.col()]),
      says: i.appends(said),
    },
    checks~,
    needs=(i, _) => needs(i),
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
}

///|
let in_by_himself : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByHimself",
  who=anybody.only(
    "whose_fire_is_out",
    me => me[guest.f.fire.then(fire.f.on)].negate(),
    or_refuse=dark,
  ),
)

///|
let in_by_spot : @m.Interaction[Enters, Unit, Guest] = enters(
  "InBySpot",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s[spot.f.fire.then(fire.f.on)].negate()
    }).on_its_own(why="any")
  },
)

///|
let in_by_condition : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByCondition",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) & s.holds_at(spot.f.fire, out)
    }).on_its_own(why="any")
  },
)

///|
let in_by_what_counts : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByWhatCounts",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      burns.is_live(s[spot.f.fire]).negate()
    }).on_its_own(why="any")
  },
)

///|
/// Nothing stands in the way: a row that is not there cannot be held, nor one that is and does not count.
let in_by_none : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNone",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s
      .has(block, b => {
        b[block.f.spot].equals(s.id()) & b[block.f.fire.then(fire.f.on)]
      })
      .negate()
    }).on_its_own(why="any")
  },
)

///|
let in_by_none_that_counts : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNoneThatCounts",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s
      .has(block, b => {
        b[block.f.spot].equals(s.id()) & burns.is_live(b[block.f.fire])
      })
      .negate()
    }).on_its_own(why="any")
  },
)

///|
let in_by_none_of_condition : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNoneOfCondition",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s
      .has(block, b => {
        b[block.f.spot].equals(s.id()) & b.holds_at(block.f.fire, aflame)
      })
      .negate()
    }).on_its_own(why="any")
  },
)

///|
let aflame : @m.Condition[Fire] = @m.condition("aflame", of=fire, f => {
  f[fire.f.on]
})

///|
/// One is there that is out.
let in_by_one : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByOne",
  who=anybody,
  spot_is=() => {
    @m.mine((s, me) => {
      s[spot.f.fire].equals(me[guest.f.fire]) &
      s.has(block, b => {
        b[block.f.spot].equals(s.id()) &
        b[block.f.fire.then(fire.f.on)].negate()
      })
    }).on_its_own(why="any")
  },
)

///|
let in_by_check : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByCheck",
  who=anybody,
  checks=i => [@m.check(h => burns.is_live(h[i.fire]).negate(), or_refuse=dark)],
)

///|
let in_by_need : @m.Interaction[Enters, Unit, Guest] = enters(
  "InByNeed",
  who=anybody,
  needs=i => {
    [
      @m.need(
        spot,
        e => @m.by_id(e[i.spot]),
        (s, _) => s[spot.f.fire.then(fire.f.on)].negate(),
        or_refuse=dark,
      ),
    ]
  },
)

///|
let ways_in : Array[@m.Interaction[Enters, Unit, Guest]] = [
  in_by_himself, in_by_spot, in_by_condition, in_by_what_counts, in_by_one, in_by_check,
  in_by_need,
]

///|
/// That there is none is held by the anchor, which guards no other row: none of these is ever opened.
let ways_kept_out : Array[@m.Interaction[Enters, Unit, Guest]] = [
  in_by_none, in_by_none_that_counts, in_by_none_of_condition,
]

///|
let gates : @m.Module = gates_with(ways_in)

///|
fn gates_with(ways : Array[@m.Interaction[Enters, Unit, Guest]]) -> @m.Module {
  @m.module_(
    "gates",
    [
      lamp.part(),
      fire.part(),
      hall.part(),
      spot.part(),
      said.part(),
      guest.part(),
      block.part(),
      lays.part(),
      invites.part(),
      sets.part(),
      ..ways.map(w => w.part()),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      looked_up(w)
      wires_of_sets(w)
    },
  )
}

///|
fn wires_of_sets(w : @m.Wiring) -> Unit {
  w.when_asked(sets, (i, _) => {
    [
      @m.at(fire, e => @m.by_id(e[i.fire], missing=@m.refuse(not_found)), (x, e) => {
        @m.always(fire_pen.apply(x.set(fire.f.on, e[i.on])))
      }),
      @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (x, e) => {
        @m.always(hall_pen.apply(x.set(hall.f.nr, e[i.nr])))
      }),
    ]
  })
}

///|
/// Whether the fire of the first one is on, and the number of the hall with it.
async fn Yard::sets(self : Yard, ids : Ids, on : Bool) -> Unit {
  ignore(
    self.does(sets, [
      sets.f.hall.to(id(ids, "Hall")),
      sets.f.fire.to(id(ids, "Fire")),
      sets.f.on.to(on),
      sets.f.nr.to(if on { 0L } else { 1L }),
    ]),
  )
}

///|
fn let_in(by : @m.Interaction[Enters, Unit, Guest]) -> Scene {
  {
    name: by.name,
    lays: async fn(yard) {
      let ids = yard.hall(1)
      yard.sets(ids, true)
      let more = yard.does(invites, [
          invites.f.spot.to(id(ids, "Spot")),
          invites.f.fire.to(id(ids, "Fire")),
        ])
        |> ids_of
      for entity, all in more {
        ids[entity] = all
      }
      ids
    },
    looks: async fn(yard, ids) {
      let me = yard.door.signed_in(
        anybody,
        id(ids, "Guest"),
        until=@m.at_ms(4_000_000_000_000L),
      )
      ignore(
        yard.does_as(me, by, [
          by.f.hall.to(id(ids, "Hall")),
          by.f.fire.to(id(ids, "Fire")),
          by.f.spot.to(id(ids, "Spot")),
        ]),
      )
    },
    first: (yard, ids) => yard.sets(ids, false),
    second: (yard, ids) => yard.sets(ids, true),
    sees: ids => {
      "SELECT 'said ' || coalesce((SELECT string_agg(\"n\"::text, ' ') FROM \"Said\" WHERE \"hall_id\" = '\{ids["Hall"][0]}'), 'nothing')"
    },
  }
}

///|
async test "whichever way it is asked whether somebody may, what is decided then goes by the same moment" {
  go_through("ways in", gates, ways_in.map(let_in))
}
