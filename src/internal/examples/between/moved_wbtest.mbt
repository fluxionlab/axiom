// A timer that goes by a row the other row points at just now, which may be another one later. Whoever turns that row
// finds the timers that go by it; one that is only just being moved there is not to be found yet.

///|
struct Buoy {
  lamp : @m.Field[Buoy, @m.Points[Lamp], @m.Mutable]
  at : @m.Field[Buoy, @m.Time, @m.Mutable]
  rung : @m.Field[Buoy, Int64, @m.Mutable]
  lit : @m.Field[Buoy, Bool, @m.Derived]
}

///|
let buoy_pen : @m.Pen[Buoy] = @m.pen(@m.name("Buoy"), c => {
  lamp: c.mutable("lamp_id", @m.points_to(lamp.name, why="it is moved")),
  at: c.mutable("at", @m.time),
  rung: c.mutable("rung", @m.int),
  lit: c.derived("lit", @m.bool),
})

///|
let buoy : @m.Entity[Buoy] = buoy_pen.entity()

///|
let tolls : @m.Timer[Buoy] = @m.timer("Tolls", of=buoy, at=b => b.at, while_=b => {
  b[buoy.f.lit]
})

///|
struct SetsOut {
  lamps : @m.Appends[SetsOut, Lamp]
  buoys : @m.Appends[SetsOut, Buoy]
}

///|
/// Two lamps that are on, and a buoy at the first.
let sets_out : @m.Interaction[SetsOut, Unit, @m.System] = @m.interaction(
  "SetsOut",
  who=@m.system,
  outcome=@m.done(),
  i => { lamps: i.appends(lamp), buoys: i.appends(buoy), },
  decide=(ctx, _, i) => {
    let one = lamp_pen.numbered(ctx, i.lamps, [lamp.f.on.to(true)])
    let two = lamp_pen.numbered(ctx, i.lamps, [lamp.f.on.to(true)])
    [
      one.row(),
      two.row(),
      buoy_pen.row(i.buoys, [
        buoy.f.lamp.to(one.id().pointer()),
        buoy.f.at.to(@m.at_ms(its_moment)),
        buoy.f.rung.to(0L),
      ]),
    ]
  },
)

///|
struct Tows {
  buoy : @m.Field[Tows, @m.Id[Buoy], @m.Told]
  lamp : @m.Field[Tows, @m.Id[Lamp], @m.Told]
}

///|
let tows : @m.Interaction[Tows, Unit, @m.System] = @m.interaction(
  "Tows",
  who=@m.system,
  outcome=@m.done(),
  i => {
    buoy: i.arg_id("buoy_id", buoy.name, @m.anyones()),
    lamp: i.arg_id("lamp_id", lamp.name, any()),
  },
)

///|
struct GoesOut {
  lamp : @m.Field[GoesOut, @m.Id[Lamp], @m.Told]
}

///|
let goes_out : @m.Interaction[GoesOut, Unit, @m.System] = @m.interaction(
  "GoesOut",
  who=@m.system,
  outcome=@m.done(),
  i => { lamp: i.arg_id("lamp_id", lamp.name, @m.anyones()), },
)

///|
let buoys : @m.Module = @m.module_(
  "buoys",
  [
    lamp.part(),
    buoy.part(),
    tolls.part(),
    sets_out.part(),
    tows.part(),
    goes_out.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(buoy.f.lit, @m.lookup(buoy.f.lamp.now_then(lamp.f.on)))
    w.on(tolls.due(), [
      @m.at(buoy, _ => @m.own_row(), (x, _) => {
        @m.always(
          buoy_pen.apply(x.set(buoy.f.rung, x[buoy.f.rung] + @m.lit(1L))),
        )
      }),
    ])
    w.when_asked(tows, (i, _) => {
      [
        @m.at(buoy, e => @m.by_id(e[i.buoy], missing=@m.refuse(not_found)), (
          x,
          e,
        ) => @m.always(buoy_pen.apply(x.set(buoy.f.lamp, e[i.lamp].pointer())))),
      ]
    })
    w.when_asked(goes_out, (i, _) => {
      [
        @m.at(lamp, e => @m.by_id(e[i.lamp], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => @m.always(lamp_pen.apply(x.set(lamp.f.on, @m.lit(false))))),
      ]
    })
  },
)

///|
/// It is moved to a lamp that goes out: whichever comes first, it has nothing to wait for in the end.
let moved_to_the_dark : Scene = {
  name: "MovedToTheDark",
  lays: async fn(yard) {
    let ids = yard.does(sets_out, []) |> ids_of
    ignore(
      @engine.dispatch(
        yard.engine,
        Due(
          timer="Tolls",
          host={ entity: "Buoy", id: ids["Buoy"][0], },
          at=its_moment,
        ),
      ),
    )
    ids
  },
  looks: (yard, ids) => {
    ignore(
      yard.does(tows, [
        tows.f.buoy.to(id(ids, "Buoy")),
        tows.f.lamp.to(id(ids, "Lamp", n=1)),
      ]),
    )
  },
  first: (yard, ids) => {
    ignore(yard.does(goes_out, [goes_out.f.lamp.to(id(ids, "Lamp", n=1))]))
  },
  second: (yard, ids) => {
    ignore(yard.does(goes_out, [goes_out.f.lamp.to(id(ids, "Lamp"))]))
  },
  sees: ids => {
    "SELECT 'rung ' || \"rung\" || CASE WHEN \{@names.fired("Tolls")} IS NULL THEN ', it may go off again' ELSE ', IT NEVER GOES OFF AGAIN' END FROM \"Buoy\" WHERE \"id\" = '\{ids["Buoy"][0]}'"
  },
}

///|
async test "a timer goes by the row it points at in the end, whoever else is about to turn that one" {
  go_through("what is moved", buoys, [moved_to_the_dark])
}
