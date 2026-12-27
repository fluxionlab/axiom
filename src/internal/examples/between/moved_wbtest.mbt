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
/// It stays by its lamp.
struct Gong {
  lamp : @m.Field[Gong, @m.Id[Lamp], @m.Link]
  at : @m.Field[Gong, @m.Time, @m.Mutable]
  heard : @m.Field[Gong, Int64, @m.Mutable]
}

///|
let gong_pen : @m.Pen[Gong] = @m.pen(@m.name("Gong"), c => {
  lamp: c.refers("lamp_id", lamp.name),
  at: c.mutable("at", @m.time),
  heard: c.mutable("heard", @m.int),
})

///|
let gong : @m.Entity[Gong] = gong_pen.entity()

///|
let strikes : @m.Timer[Gong] = @m.timer("Strikes", of=gong, at=g => g.at, while_=g => {
  g[gong.f.lamp.then(lamp.f.on)]
})

///|
struct SetsOut {
  lamps : @m.Appends[SetsOut, Lamp]
  buoys : @m.Appends[SetsOut, Buoy]
  gongs : @m.Appends[SetsOut, Gong]
}

///|
/// Two lamps that are on, and a buoy and a gong at the first.
let sets_out : @m.Interaction[SetsOut, Unit, @m.System] = @m.interaction(
  "SetsOut",
  who=@m.system,
  outcome=@m.done(),
  i => {
    lamps: i.appends(lamp),
    buoys: i.appends(buoy),
    gongs: i.appends(gong),
  },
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
      gong_pen.row(i.gongs, [
        gong.f.lamp.to(one.id()),
        gong.f.at.to(@m.at_ms(its_moment)),
        gong.f.heard.to(0L),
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
struct IsHeard {
  gong : @m.Field[IsHeard, @m.Id[Gong], @m.Told]
}

///|
let is_heard : @m.Interaction[IsHeard, Unit, @m.System] = @m.interaction(
  "IsHeard",
  who=@m.system,
  outcome=@m.done(),
  i => { gong: i.arg_id("gong_id", gong.name, @m.anyones()), },
)

///|
fn[V] heard_once_more(x : @m.Host[Gong, V]) -> @m.Then[Gong, V] {
  gong_pen.apply(x.set(gong.f.heard, x[gong.f.heard] + @m.lit(1L)))
}

///|
let buoys : @m.Module = @m.module_(
  "buoys",
  [
    lamp.part(),
    buoy.part(),
    tolls.part(),
    gong.part(),
    strikes.part(),
    is_heard.part(),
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
    w.on(strikes.due(), [
      @m.at(gong, _ => @m.own_row(), (x, _) => @m.always(heard_once_more(x))),
    ])
    w.when_asked(is_heard, (i, _) => {
      [
        @m.at(gong, e => @m.by_id(e[i.gong], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => @m.always(heard_once_more(x))),
      ]
    })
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
/// The lamp goes out, so that the gong has nothing to wait for any more, while it is changed itself. Whoever changes
/// it goes by the lamp, and whoever puts out the lamp writes the gong: neither may wait for the other.
let changed_in_the_dark : Scene = {
  name: "ChangedInTheDark",
  lays: async fn(yard) {
    let ids = yard.does(sets_out, []) |> ids_of
    ignore(
      @engine.dispatch(
        yard.engine,
        Due(
          timer="Strikes",
          host={ entity: "Gong", id: ids["Gong"][0], },
          at=its_moment,
        ),
      ),
    )
    ids
  },
  looks: (yard, ids) => {
    ignore(yard.does(goes_out, [goes_out.f.lamp.to(id(ids, "Lamp"))]))
  },
  first: (yard, ids) => {
    ignore(yard.does(is_heard, [is_heard.f.gong.to(id(ids, "Gong"))]))
  },
  second: (yard, ids) => {
    ignore(yard.does(is_heard, [is_heard.f.gong.to(id(ids, "Gong"))]))
  },
  sees: ids => {
    "SELECT 'heard ' || \"heard\" || CASE WHEN \{@names.fired("Strikes")} IS NULL THEN ', it may go off again' ELSE ', IT NEVER GOES OFF AGAIN' END FROM \"Gong\" WHERE \"id\" = '\{ids["Gong"][0]}'"
  },
}

///|
async test "a timer goes by the row it points at in the end, whoever else is about to turn that one" {
  go_through("what is moved", buoys, [moved_to_the_dark, changed_in_the_dark])
}
