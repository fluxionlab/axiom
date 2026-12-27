// A decision goes by the meadows of a street that are dear and whose keeper has an office, two references away, and
// gives new versions by which others are dear. Whether each is one of those by what is given is asked for all at once.

///|
struct Meadow {
  street : @m.Field[Meadow, @m.Id[Street], @m.Link]
  keeper : @m.Field[Meadow, @m.Id[Keeper], @m.Link]
  price : @m.Field[Meadow, Int64, @m.Mutable]
}

///|
let meadow_pen : @m.Pen[Meadow] = @m.pen(@m.name("Meadow"), c => {
  street: c.refers("street_id", street.name),
  keeper: c.refers("keeper_id", keeper.name),
  price: c.mutable("price", @m.int),
})

///|
let meadow : @m.Entity[Meadow] = meadow_pen.entity()

///|
let of_an_office : @m.Condition[Meadow] = @m.condition(
  "of_an_office",
  of=meadow,
  x => {
    x[meadow.f.keeper.then(keeper.f.office).then(office.f.nr)].at_least(
      @m.lit(0L),
    )
  },
)

///|
struct Stakes {
  street : @m.Field[Stakes, @m.Id[Street], @m.Told]
  keepers : @m.Field[Stakes, Array[@m.Id[Keeper]], @m.Told]
  meadows : @m.Appends[Stakes, Meadow]
}

///|
/// A cheap meadow of the street for each of these.
let stakes : @m.Interaction[Stakes, Unit, @m.System] = @m.interaction(
  "Stakes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    street: i.arg_id("street_id", street.name, @m.anyones()),
    keepers: i.arg_ids(
      "keeper_ids",
      keeper.name,
      @m.anyones().on_its_own(why="a keeper may have many meadows"),
    ),
    meadows: i.appends(meadow),
  },
  decide=(_, args, i) => {
    args[i.keepers].map(k => {
      meadow_pen.row(i.meadows, [
        meadow.f.street.to(args[i.street]),
        meadow.f.keeper.to(k),
        meadow.f.price.to(1L),
      ])
    })
  },
)

///|
struct Prices {
  street : @m.Field[Prices, @m.Id[Street], @m.Told]
  meadows : @m.Field[Prices, Array[@m.Id[Meadow]], @m.Told]
  dear : @m.ProtectsSet[Prices, Meadow, Street]
  terms : @m.Rewrites[Prices, Meadow]
}

///|
let prices : @m.Interaction[Prices, Unit, @m.System] = @m.interaction(
  "Prices",
  who=@m.system,
  outcome=@m.done(),
  i => {
    street: i.arg_id("street_id", street.name, @m.anyones()),
    meadows: i.arg_ids(
      "meadow_ids",
      meadow.name,
      @m.anyones().on_its_own(why="they are all of that street"),
    ),
    dear: i.protects_set(
      meadow,
      within=p => p.street,
      where_=(p, _) => {
        p[meadow.f.price].at_least(@m.lit(100L)) & p.holds(of_an_office)
      },
      may_grow="a street has room for all",
      p => [p.keeper.col()],
    ),
    terms: i.rewrites(meadow, p => [p.price.col()]),
  },
  decide=(ctx, args, i) => {
    ignore(ctx.all(i.dear, args[i.street]))
    let out = []
    for id in args[i.meadows] {
      guard ctx.old(i.terms, id) is Some(old) else { continue }
      out.push(
        meadow_pen.version(i.terms, old, [
          meadow.f.price.becomes(old[meadow.f.price] + 100L),
        ]),
      )
    }
    out
  },
  does=(i, _) => {
    [
      @m.each(
        meadow,
        within=meadow.f.street,
        of=e => e[i.street],
        missing=not_found,
        where_=(_, _) => @m.lit(true),
        (x, _) => @m.always(meadow_pen.apply(x.rewrite(i.terms))),
      ),
    ]
  },
)

///|
async test "new versions of many, each of which is by that one of those a decision went by" {
  let module_ = streets_with([meadow.part(), stakes.part(), prices.part()])
  on_both(under => Yard::open(under, module_, []), async fn(yard) {
    takes_the_same(
      yard,
      "so many new versions, each then one of those the decision goes by",
      async fn(many) {
        let system = yard.door.system("the yard")
        let id = yard.lays(many).0
        let meadows = yard.does(stakes, system, [
            stakes.f.street.to(@m.Id::parse(id)),
            stakes.f.keepers.to(yard.keepers(id)),
          ]).born
          .iter()
          .filter(r => r.entity == "Meadow")
          .map(r => @m.Id::parse(r.id))
          .collect()
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(prices, system, [
              prices.f.street.to(@m.Id::parse(id)),
              prices.f.meadows.to(meadows),
            ]),
          )
        })
        guard yard.watched.under.query(
            "SELECT count(*) || ' dear' FROM \"Meadow\" WHERE \"street_id\" = '\{id}' AND \"price\" = 101",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("there is no count")
        }
        (sent, says)
      },
      n => ["\{n} dear"],
    )
  })
}
