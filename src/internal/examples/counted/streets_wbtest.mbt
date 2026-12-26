// Two sets in one another: the houses of a street, and the rooms of each. Whether the door of a house is shut
// is told by its keeper, and what is written for a house points at what its keeper points at.

///|
struct Office {
  nr : @m.Field[Office, Int64, @m.Fixed]
}

///|
let office_pen : @m.Pen[Office] = @m.pen(@m.name("Office"), c => {
  nr: c.col("nr", @m.int),
})

///|
let office : @m.Entity[Office] = office_pen.entity()

///|
struct Keeper {
  office : @m.Field[Keeper, @m.Id[Office], @m.Link]
  keys : @m.Field[Keeper, Int64, @m.Fixed]
}

///|
let keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  office: c.refers("office_id", office.name),
  keys: c.col("keys", @m.int),
})

///|
let keeper : @m.Entity[Keeper] = keeper_pen.entity()

///|
struct Street {
  state : @m.Field[Street, Phase, @m.Staged]
}

///|
let street_pen : @m.Pen[Street] = @m.pen(@m.name("Street"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let street : @m.Entity[Street] = street_pen.entity()

///|
struct House {
  street : @m.Field[House, @m.Id[Street], @m.Link]
  /// What the last chamber is, and what the last is that is written of it: the second goes by an order the
  /// database does not know.
  last : @m.Field[House, Int64?, @m.Derived]
  words : @m.Field[House, Int64?, @m.Derived]
  keeper : @m.Field[House, @m.Id[Keeper], @m.Link]
  state : @m.Field[House, Phase, @m.Staged]
}

///|
let house_pen : @m.Pen[House] = @m.pen(@m.name("House"), c => {
  street: c.refers("street_id", street.name),
  last: c.derived("last", @m.opt(@m.int)),
  words: c.derived("words", @m.opt(@m.int)),
  keeper: c.refers("keeper_id", keeper.name),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let house : @m.Entity[House] = house_pen.entity()

///|
struct Chamber {
  house : @m.Field[Chamber, @m.Id[House], @m.Link]
  nr : @m.Field[Chamber, Int64, @m.Fixed]
  state : @m.Field[Chamber, Phase, @m.Staged]
}

///|
let chamber_pen : @m.Pen[Chamber] = @m.pen(@m.name("Chamber"), c => {
  house: c.refers("house_id", house.name),
  nr: c.col("nr", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let chamber : @m.Entity[Chamber] = chamber_pen.entity()

///|
struct Notice {
  house : @m.Field[Notice, @m.Id[House], @m.Link]
  office : @m.Field[Notice, @m.Id[Office], @m.Link]
}

///|
let notice_pen : @m.Pen[Notice] = @m.pen(@m.name("Notice"), c => {
  house: c.refers("house_id", house.name),
  office: c.refers("office_id", office.name),
})

///|
let notice : @m.Entity[Notice] = notice_pen.entity()

///|
struct Lays {
  many : @m.Field[Lays, Int64, @m.Told]
  offices : @m.Appends[Lays, Office]
  keepers : @m.Appends[Lays, Keeper]
  streets : @m.Appends[Lays, Street]
  houses : @m.Appends[Lays, House]
  chambers : @m.Appends[Lays, Chamber]
}

///|
/// A street of so many houses, each with a keeper of its own, who has an office of their own, and one chamber.
let lays : @m.Interaction[Lays, Unit, @m.System] = @m.interaction(
  "Lays",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    offices: i.appends(office),
    keepers: i.appends(keeper),
    streets: i.appends(street),
    houses: i.appends(house),
    chambers: i.appends(chamber),
  },
  decide=(ctx, args, i) => {
    let at = street_pen.numbered(ctx, i.streets, [street.f.state.born(Open)])
    let out = [at.row()]
    for n in 0L..<args[i.many] {
      let o = office_pen.numbered(ctx, i.offices, [office.f.nr.to(n)])
      let k = keeper_pen.numbered(ctx, i.keepers, [
        keeper.f.office.to(o.id()),
        keeper.f.keys.to(1L),
      ])
      let h = house_pen.numbered(ctx, i.houses, [
        house.f.street.to(at.id()),
        house.f.keeper.to(k.id()),
        house.f.state.born(Open),
      ])
      out.append([
        o.row(),
        k.row(),
        h.row(),
        chamber_pen.row(i.chambers, [
          chamber.f.house.to(h.id()),
          chamber.f.nr.to(1L),
          chamber.f.state.born(Open),
        ]),
      ])
    }
    out
  },
)

///|
struct Shuts {
  street : @m.Field[Shuts, @m.Id[Street], @m.Told]
}

///|
let shuts : @m.Interaction[Shuts, Unit, @m.System] = @m.interaction(
  "Shuts",
  who=@m.system,
  outcome=@m.done(),
  i => { street: i.arg_id("street_id", street.name, @m.anyones()), },
)

///|
let streets : @m.Module = @m.module_(
  "streets",
  [
    office.part(),
    keeper.part(),
    street.part(),
    house.part(),
    chamber.part(),
    notice.part(),
    lays.part(),
    shuts.part(),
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
        x[chamber.f.nr] + @m.lit(1L)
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
            h[house.f.state].among([Ended]) &
            h[house.f.keeper.then(keeper.f.keys)].at_least(@m.lit(1L))
          },
          or_refuse=over,
        ),
        (c, _) => goes(chamber_pen, c, chamber.f.state, Ended),
      ),
      @m.at(house, e => @m.by_id(e.id()), (h, _) => {
        @m.always(
          notice_pen.births(_ => {
            [
              notice.f.house.from(h.id()),
              notice.f.office.from(h[house.f.keeper.then(keeper.f.office)]),
            ]
          }),
        )
      }),
    ])
  },
)

///|
test "nothing is wrong with a street and its houses" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([streets.plan(cap)]).map(f => {
      "\{f.check} \{f.at}: \{f.what}"
    }),
    [],
  )
}

///|
async fn Yard::street(self : Yard, id : String) -> String {
  let sql = "SELECT 'last ' || (SELECT coalesce(sum(\"last\" * 10 + \"words\"), 0) FROM \"House\" WHERE \"street_id\" = s.\"id\") || '; ended ' || (SELECT count(*) FROM \"Chamber\" c JOIN \"House\" h ON h.\"id\" = c.\"house_id\" WHERE h.\"street_id\" = s.\"id\" AND c.\"state\" = 'ended') || '; notices ' || (SELECT count(DISTINCT n.\"office_id\") FROM \"Notice\" n JOIN \"House\" h ON h.\"id\" = n.\"house_id\" WHERE h.\"street_id\" = s.\"id\") FROM \"Street\" s WHERE s.\"id\" = '\{id}'"
  guard self.watched.under.query(sql, []) is [row] &&
    row.get_at(0) is Some(Text(says)) else {
    fail("the street is gone")
  }
  says
}

///|
/// Lays a street of so many houses: which it is, and what was sent.
async fn Yard::lays(self : Yard, many : Int32) -> (String, Array[Sent]) {
  let mut id = ""
  let sent = self.watched.during(() => {
    id = self.does(lays, self.door.system("the yard"), [
        lays.f.many.to(many.to_int64()),
      ]).born[0].id
  })
  (id, sent)
}

///|
/// Many rows are made, each with rows of its own that something of it is taken from: whoever has just been made has
/// none in the database, and nobody looks there.
async test "rows are made together with those that what they show is taken from" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    takes_the_same(
      yard,
      "a street is laid, and each house shows its last chamber",
      async fn(many) {
        let (id, sent) = yard.lays(many)
        (sent, yard.street(id))
      },
      n => ["last \{11 * n}; ended 0; notices 0"],
    )
  })
}

///|
/// Each house goes through a set of its own behind a door of its own, and the notice for it points at an office
/// that is two rows away.
async test "sets in one another, behind doors that another row tells of" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    takes_the_same(
      yard,
      "a street is shut, and each house",
      async fn(many) {
        let (id, _) = yard.lays(many)
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(shuts, yard.door.system("the yard"), [
              shuts.f.street.to(@m.Id::parse(id)),
            ]),
          )
        })
        (sent, yard.street(id))
      },
      n => ["last \{11 * n}; ended \{n}; notices \{n}"],
    )
  })
}
