// Each house of a street goes through its rooms, behind a door of its own. Whether that is shut hangs on the office
// of who keeps the house, two rows away, and no other rule goes by either of them.

///|
struct Adds {
  houses : @m.Field[Adds, Array[@m.Id[House]], @m.Told]
  street : @m.Field[Adds, @m.Id[Street], @m.Told]
  read : @m.Protects[Adds, House]?
  all : @m.ProtectsSet[Adds, House, Street]?
  rows : @m.Appends[Adds, Chamber]
}

///|
/// One more chamber for each of these houses, handed over by a decision. `reads`: it asks for the houses first, each
/// of them and all of the street, and is then gone through once before anything is held.
fn adds_so(
  name : String,
  reads : Bool,
) -> @m.Interaction[Adds, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      houses: i.arg_ids(
        "house_ids",
        house.name,
        @m.anyones().on_its_own(
          why="nobody asks for the street of a house here",
        ),
      ),
      street: i.arg_id("street_id", street.name, @m.anyones()),
      read: if reads {
        Some(i.protects(house, h => [h.state.col()]))
      } else {
        None
      },
      all: if reads {
        Some(
          i.protects_set(
            house,
            within=h => h.street,
            may_grow="a street is laid once",
            h => [h.since.col()],
          ),
        )
      } else {
        None
      },
      rows: i.appends(chamber),
    },
    decide=(ctx, args, i) => {
      if i.read is Some(read) {
        ignore(ctx.many(read, args[i.houses]))
      }
      if i.all is Some(all) {
        ignore(ctx.all(all, args[i.street]))
      }
      args[i.houses].map(at => {
        chamber_pen.row(i.rows, [
          chamber.f.house.to(at),
          chamber.f.nr.to(2L),
          chamber.f.state.born(Open),
        ])
      })
    },
  )
}

///|
let adds : @m.Interaction[Adds, Unit, @m.System] = adds_so("Adds", false)

///|
let looks_and_adds : @m.Interaction[Adds, Unit, @m.System] = adds_so(
  "LooksAndAdds", true,
)

///|
struct LooksAndShuts {
  street : @m.Field[LooksAndShuts, @m.Id[Street], @m.Told]
  all : @m.ProtectsSet[LooksAndShuts, House, Street]
}

///|
/// The street is shut by a decision that has looked at all its houses.
let looks_and_shuts : @m.Interaction[LooksAndShuts, Unit, @m.System] = @m.interaction(
  "LooksAndShuts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    street: i.arg_id("street_id", street.name, @m.anyones()),
    all: i.protects_set(
      house,
      within=h => h.street,
      may_grow="a street is laid once",
      h => [h.since.col()],
    ),
  },
  decide=(ctx, args, i) => {
    ignore(ctx.all(i.all, args[i.street]))
    []
  },
)

///|
let doors : @m.Module = @m.module_(
  "doors",
  [
    office.part(),
    keeper.part(),
    street.part(),
    house.part(),
    chamber.part(),
    notice.part(),
    walk.part(),
    lays.part(),
    shuts.part(),
    looks_and_shuts.part(),
    adds.part(),
    looks_and_adds.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(
      house.f.last,
      @m.latest(chamber, by=chamber.f.house, value=x => x[chamber.f.nr], order=x => {
        x[chamber.f.nr]
      }),
    )
    w.compute(
      house.f.words,
      @m.latest(chamber, by=chamber.f.house, value=x => x[chamber.f.nr], order=x => {
        x[chamber.f.nr]
      }),
    )
    w.when_asked(shuts, (i, _) => {
      [
        @m.at(
          street,
          e => @m.by_id(e[i.street], missing=@m.refuse(not_found)),
          (s, _) => goes(street_pen, s, street.f.state, Ended),
        ),
      ]
    })
    w.when_asked(looks_and_shuts, (i, _) => {
      [
        @m.at(
          street,
          e => @m.by_id(e[i.street], missing=@m.refuse(not_found)),
          (s, _) => goes(street_pen, s, street.f.state, Ended),
        ),
      ]
    })
    w.on(street.f.state.enters(Ended), [
      @m.each(
        house,
        within=house.f.street,
        of=e => e.id(),
        where_=(h, _) => h[house.f.state].among([Open]),
        door=@m.closed(
          (s, _) => s[street.f.state].among([Ended]),
          or_refuse=over,
        ),
        (h, _) => goes(house_pen, h, house.f.state, Ended),
      ),
    ])
    w.on(house.f.state.enters(Ended), [
      @m.each(
        chamber,
        within=chamber.f.house,
        of=e => e.id(),
        where_=(c, _) => c[chamber.f.state].among([Open]),
        door=@m.closed(
          (h, _) => {
            h[house.f.keeper.then(keeper.f.office).then(office.f.nr)].at_least(
              @m.lit(0L),
            ) &
            h[house.f.state].among([Ended])
          },
          or_refuse=over,
        ),
        (c, e) => {
          chamber_pen.in_turn(
            by=[e[house.f.since].first_least()],
            goes(chamber_pen, c, chamber.f.state, Ended),
          )
        },
      ),
    ])
  },
)

///|
/// By the end every door has to be shut: what tells of them is read for all of them at once.
async test "many doors, and what each hangs on is two rows away" {
  shut_down("many doors are shut, by what is two rows away", (yard, street) => {
    yard.does(shuts, yard.door.system("the yard"), [shuts.f.street.to(street)])
  })
}

///|
async test "many doors, by a decision that has looked first" {
  shut_down("many doors are shut, by a decision that has looked", (yard, street) => {
    yard.does(looks_and_shuts, yard.door.system("the yard"), [
      looks_and_shuts.f.street.to(street),
    ])
  })
}

///|
async fn shut_down(
  what : String,
  shut : async (Yard, @m.Id[Street]) -> @run.Outcome,
) -> Unit {
  on_both(under => Yard::open(under, doors, []), async fn(yard) {
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let (id, _) = yard.lays(many)
        let sent = yard.watched.during(() => {
          ignore(shut(yard, @m.Id::parse(id)))
        })
        (sent, yard.street(id))
      },
      n => ["ended \{n};"],
    )
  })
}

///|
/// Many come in at once, each behind a door of its own, and none is shut.
async test "many are handed over, and whether each may come in is told two rows away" {
  come_in(
    adds, "many come in, each behind a door that hangs on what is two rows away",
  )
}

///|
async test "many are handed over by what was read first, each behind a door" {
  come_in(
    looks_and_adds, "many come in behind doors, by a decision that has looked",
  )
}

///|
async fn come_in(
  by : @m.Interaction[Adds, Unit, @m.System],
  what : String,
) -> Unit {
  on_both(under => Yard::open(under, doors, []), async fn(yard) {
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let (id, _) = yard.lays(many)
        let houses = yard.watched.under
          .query("SELECT \"id\" FROM \"House\" WHERE \"street_id\" = '\{id}'", [])
          .map(row => {
            guard row.get_at(0) is Some(Text(id)) else { abort("no id") }
            @m.Id::parse(id)
          })
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(by, yard.door.system("the yard"), [
              by.f.street.to(@m.Id::parse(id)),
              by.f.houses.to(houses),
            ]),
          )
        })
        (sent, yard.street(id))
      },
      n => ["last \{22 * n};"],
    )
  })
}
