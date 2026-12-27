// A decision goes by the houses of a street whose keeper has an office, two references away, and more come
// among them: it puts them there itself, or a rule does.

///|
let has_office : @m.Condition[House] = @m.condition("has_office", of=house, h => {
  h[house.f.keeper.then(keeper.f.office).then(office.f.nr)].at_least(@m.lit(0L))
})

///|
struct Builds {
  street : @m.Field[Builds, @m.Id[Street], @m.Told]
  keepers : @m.Field[Builds, Array[@m.Id[Keeper]], @m.Told]
  set : @m.ProtectsSet[Builds, House, Street]
  houses : @m.Appends[Builds, House]
}

///|
/// For each keeper it is told of one more house, which is one of those it has gone by.
let builds : @m.Interaction[Builds, Unit, @m.System] = @m.interaction(
  "Builds",
  who=@m.system,
  outcome=@m.done(),
  i => {
    street: i.arg_id("street_id", street.name, @m.anyones()),
    keepers: i.arg_ids(
      "keeper_ids",
      keeper.name,
      @m.anyones().on_its_own(why="a keeper may have many houses"),
    ),
    set: i.protects_set(
      house,
      within=h => h.street,
      where_=(h, _) => h.holds(has_office),
      may_grow="a street has room for all",
      h => [h.keeper.col()],
    ),
    houses: i.appends(house),
  },
  decide=(ctx, args, i) => {
    ignore(ctx.all(i.set, args[i.street]))
    args[i.keepers].map(k => {
      house_pen.row(i.houses, [
        house.f.street.to(args[i.street]),
        house.f.keeper.to(k),
        house.f.since.to(@m.at_ms(1_600_000_000_000L)),
        house.f.state.born(Open),
      ])
    })
  },
)

///|
/// Whether each is one of those the decision has gone by is told by its keeper, and all keepers are read at once.
async test "more come among those a decision went by, which another row tells of" {
  on_both(under => Yard::open(under, streets_with([builds.part()]), []), async fn(
    yard,
  ) {
    takes_the_same(
      yard,
      "as many houses more, each with a keeper of its own",
      async fn(many) {
        let (id, _) = yard.lays(many)
        let keepers = yard.keepers(yard.lays(many).0)
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(builds, yard.door.system("the yard"), [
              builds.f.street.to(@m.Id::parse(id)),
              builds.f.keepers.to(keepers),
            ]),
          )
        })
        (sent, "\{yard.keepers(id).length()} houses")
      },
      n => ["\{2 * n} houses"],
    )
  })
}

///|
/// Where a house is to be built, and for whom.
struct Lot {
  street : @m.Field[Lot, @m.Id[Street], @m.Link]
  keeper : @m.Field[Lot, @m.Id[Keeper], @m.Link]
}

///|
let lot_pen : @m.Pen[Lot] = @m.pen(@m.name("Lot"), c => {
  street: c.refers("street_id", street.name),
  keeper: c.refers("keeper_id", keeper.name),
})

///|
let lot : @m.Entity[Lot] = lot_pen.entity()

///|
struct Grows {
  street : @m.Field[Grows, @m.Id[Street], @m.Told]
  /// The street whose houses the rules look at.
  like : @m.Field[Grows, @m.Id[Street], @m.Told]
  keepers : @m.Field[Grows, Array[@m.Id[Keeper]], @m.Told]
  set : @m.ProtectsSet[Grows, House, Street]
  lots : @m.Appends[Grows, Lot]
}

///|
/// It goes by the houses of the street that are in this state, and puts none there. For each keeper it is told of
/// there is a lot.
fn grows(
  name : String,
  state : Phase,
) -> @m.Interaction[Grows, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      street: i.arg_id("street_id", street.name, @m.anyones()),
      like: i.arg_id("like_id", street.name, @m.anyones()),
      keepers: i.arg_ids(
        "keeper_ids",
        keeper.name,
        @m.anyones().on_its_own(why="a keeper may have many houses"),
      ),
      set: i.protects_set(
        house,
        within=h => h.street,
        where_=(h, _) => h[house.f.state].among([state]) & h.holds(has_office),
        may_grow="a street has room for all",
        h => [h.keeper.col()],
      ),
      lots: i.appends(lot),
    },
    decide=(ctx, args, i) => {
      ignore(ctx.all(i.set, args[i.street]))
      args[i.keepers].map(k => {
        lot_pen.row(i.lots, [
          lot.f.street.to(args[i.street]),
          lot.f.keeper.to(k),
        ])
      })
    },
  )
}

///|
let grows_by_lots : @m.Interaction[Grows, Unit, @m.System] = grows(
  "GrowsByLots",
  Open,
)

///|
let grows_alike : @m.Interaction[Grows, Unit, @m.System] = grows(
  "GrowsAlike",
  Open,
)

///|
let grows_by_change : @m.Interaction[Grows, Unit, @m.System] = grows(
  "GrowsByChange",
  Ended,
)

///|
/// Goes through the houses of the other street.
fn like_these(
  cases : (@m.Host[House, Grows], @m.Event[House, Grows]) -> @m.Cases[
    House,
    Grows,
  ],
) -> (Grows) -> @m.Step[Grows] {
  i => {
    @m.each(
      house,
      within=house.f.street,
      of=e => e[i.like],
      where_=(h, _) => h[house.f.state].among([Open]),
      through=house_pen.rows_in_turn(by=[house.f.since.rising()]),
      door=@m.still_open(why="a street has room for all"),
      cases,
    )
  }
}

///|
let growing : @m.Module = streets_with(
  [lot.part(), grows_by_lots.part(), grows_alike.part(), grows_by_change.part()],
  wires=w => {
    w.on(lot.born(), [
      @m.at(street, e => @m.by_id(e[lot.f.street]), (s, e) => {
        @m.always(
          house_pen.births(_ => {
            [
              house.f.street.from(s.id()),
              house.f.keeper.from(e[lot.f.keeper]),
              house.f.since.from(e.now()),
              house.f.state.born(Open),
            ]
          }),
        )
      }),
    ])
    w.when_asked(grows_alike, (i, _) => {
      [
        like_these((h, e) => {
          @m.always(
            house_pen.births(_ => {
              [
                house.f.street.from(e[i.street]),
                house.f.keeper.from(h[house.f.keeper]),
                house.f.since.from(e.now()),
                house.f.state.born(Open),
              ]
            }),
          )
        })(i),
      ]
    })
    w.when_asked(grows_by_change, (i, _) => {
      [like_these((h, _) => goes(house_pen, h, house.f.state, Ended))(i)]
    })
  },
)

///|
/// So many houses come among those the decision has gone by. `like`: whether the rule looks at the houses of another
/// street, or at those of the same. `told`: whether the decision is told of keepers.
async fn Yard::grows(
  self : Yard,
  by : @m.Interaction[Grows, Unit, @m.System],
  many : Int32,
  told~ : Bool,
  same~ : Bool,
) -> (Array[Sent], String) {
  let (id, _) = self.lays(many)
  let other = if same { id } else { self.lays(many).0 }
  let keepers = if told { self.keepers(other) } else { [] }
  let sent = self.watched.during(() => {
    ignore(
      self.does(by, self.door.system("the yard"), [
        by.f.street.to(@m.Id::parse(id)),
        by.f.like.to(@m.Id::parse(other)),
        by.f.keepers.to(keepers),
      ]),
    )
  })
  (sent, "\{self.keepers(id).length()} houses; \{self.street(id)}")
}

///|
async test "each of many causes puts one more among those a decision went by" {
  on_both(under => Yard::open(under, growing, []), async fn(yard) {
    takes_the_same(
      yard,
      "so many causes, and a rule puts one more there for each",
      many => yard.grows(grows_by_lots, many, told=true, same=false),
      n => ["\{2 * n} houses"],
    )
  })
}

///|
async test "one rule puts more among those a decision went by, one for each row it goes through" {
  on_both(under => Yard::open(under, growing, []), async fn(yard) {
    takes_the_same(
      yard,
      "a rule goes through so many rows, and puts one more there for each",
      many => yard.grows(grows_alike, many, told=false, same=false),
      n => ["\{2 * n} houses"],
    )
  })
}

///|
async test "one rule changes many so that they are among those a decision went by" {
  on_both(under => Yard::open(under, growing, []), async fn(yard) {
    takes_the_same(
      yard,
      "a rule changes so many, and each comes among those",
      many => yard.grows(grows_by_change, many, told=false, same=true),
      n => ["\{n} houses", "ended \{n}"],
    )
  })
}
