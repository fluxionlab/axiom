// A decision goes by the houses of a street whose keeper has a key, and puts more of them there.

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
