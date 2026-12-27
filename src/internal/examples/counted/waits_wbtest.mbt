// Many timers wait for as long as the rows above say so. When one of those says no more, all of them forget that they
// went off, and however many they are it takes the same statements.

///|
struct Shore {
  open : @m.Field[Shore, Bool, @m.Mutable]
}

///|
let shore_pen : @m.Pen[Shore] = @m.pen(@m.name("Shore"), c => {
  open: c.mutable("open", @m.bool),
})

///|
let shore : @m.Entity[Shore] = shore_pen.entity()

///|
struct Pier {
  shore : @m.Field[Pier, @m.Id[Shore], @m.Link]
  open : @m.Field[Pier, Bool, @m.Mutable]
}

///|
let pier_pen : @m.Pen[Pier] = @m.pen(@m.name("Pier"), c => {
  shore: c.refers("shore_id", shore.name),
  open: c.mutable("open", @m.bool),
})

///|
let pier : @m.Entity[Pier] = pier_pen.entity()

///|
struct Beacon {
  pier : @m.Field[Beacon, @m.Id[Pier], @m.Link]
  hour : @m.Field[Beacon, @m.Time, @m.Mutable]
  lit : @m.Field[Beacon, Int64, @m.Mutable]
}

///|
let beacon_pen : @m.Pen[Beacon] = @m.pen(@m.name("Beacon"), c => {
  pier: c.refers("pier_id", pier.name),
  hour: c.mutable("hour", @m.time),
  lit: c.mutable("lit", @m.int),
})

///|
let beacon : @m.Entity[Beacon] = beacon_pen.entity()

///|
let beacon_lights : @m.Timer[Beacon] = @m.timer(
  "BeaconLights",
  of=beacon,
  at=b => b.hour,
  while_=b => {
    let up = beacon.f.pier
    b[up.then(pier.f.open)] & b[up.then(pier.f.shore).then(shore.f.open)]
  },
)

///|
struct Moors {
  many : @m.Field[Moors, Int64, @m.Told]
  hour : @m.Field[Moors, @m.Time, @m.Told]
  shores : @m.Appends[Moors, Shore]
  piers : @m.Appends[Moors, Pier]
  beacons : @m.Appends[Moors, Beacon]
}

///|
/// A shore of so many piers, each with a beacon.
let moors : @m.Interaction[Moors, Unit, @m.System] = @m.interaction(
  "Moors",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    hour: i.arg("hour", @m.time),
    shores: i.appends(shore),
    piers: i.appends(pier),
    beacons: i.appends(beacon),
  },
  decide=(ctx, args, i) => {
    let at = shore_pen.numbered(ctx, i.shores, [shore.f.open.to(true)])
    let out = [at.row()]
    for _ in 0L..<args[i.many] {
      let p = pier_pen.numbered(ctx, i.piers, [
        pier.f.shore.to(at.id()),
        pier.f.open.to(true),
      ])
      out.append([
        p.row(),
        beacon_pen.row(i.beacons, [
          beacon.f.pier.to(p.id()),
          beacon.f.hour.to(args[i.hour]),
          beacon.f.lit.to(0L),
        ]),
      ])
    }
    out
  },
)

///|
struct OnShore {
  shore : @m.Field[OnShore, @m.Id[Shore], @m.Told]
}

///|
fn on_shore(name : String) -> @m.Interaction[OnShore, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    shore: i.arg_id("shore_id", shore.name, @m.anyones()),
  })
}

///|
let shuts_shore : @m.Interaction[OnShore, Unit, @m.System] = on_shore(
  "ShutsShore",
)

///|
let shuts_piers : @m.Interaction[OnShore, Unit, @m.System] = on_shore(
  "ShutsPiers",
)

///|
let beacons : @m.Module = @m.module_(
  "beacons",
  [
    shore.part(),
    pier.part(),
    beacon.part(),
    beacon_lights.part(),
    moors.part(),
    shuts_shore.part(),
    shuts_piers.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.on(beacon_lights.due(), [
      @m.at(beacon, _ => @m.own_row(), (b, _) => {
        @m.always(
          beacon_pen.apply(b.set(beacon.f.lit, b[beacon.f.lit] + @m.lit(1L))),
        )
      }),
    ])
    w.when_asked(shuts_shore, (i, _) => {
      [
        @m.at(shore, e => @m.by_id(e[i.shore]), (s, _) => {
          @m.always(shore_pen.apply(s.set(shore.f.open, @m.lit(false))))
        }),
      ]
    })
    w.when_asked(shuts_piers, (i, _) => {
      [
        @m.each(
          pier,
          within=pier.f.shore,
          of=e => e[i.shore],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (p, _) => @m.always(pier_pen.apply(p.set(pier.f.open, @m.lit(false)))),
        ),
      ]
    })
  },
)

///|
async test "a row is shut above many that a timer has gone off for" {
  waits_no_more(
    shuts_shore, "a row two above is shut, and many timers wait no more",
  )
}

///|
async test "many rows are shut, and below each is one that a timer has gone off for" {
  waits_no_more(
    shuts_piers, "many rows are shut, and a timer below each waits no more",
  )
}

///|
async fn waits_no_more(
  by : @m.Interaction[OnShore, Unit, @m.System],
  what : String,
) -> Unit {
  on_both(under => Yard::open(under, beacons, []), async fn(yard) {
    let under = yard.watched.under
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let system = yard.door.system("the yard")
        let at = yard.does(moors, system, [
            moors.f.many.to(many.to_int64()),
            moors.f.hour.to(@m.at_ms(1_750_000_000_000L)),
          ]).born[0].id
        // As if it had gone off for each: how that comes about is looked at elsewhere.
        let mine = "\"pier_id\" IN (SELECT \"id\" FROM \"Pier\" WHERE \"shore_id\" = '\{at}')"
        let gone_off = "\"BeaconLights.fired\""
        ignore(
          under.execute("UPDATE \"Beacon\" SET \{gone_off} = 1 WHERE \{mine}", []),
        )
        let sent = yard.watched.during(() => {
          ignore(yard.does(by, system, [by.f.shore.to(@m.Id::parse(at))]))
        })
        guard under.query(
            "SELECT 'waiting again ' || count(*) FROM \"Beacon\" WHERE \{mine} AND \{gone_off} IS NULL",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("nothing is said")
        }
        (sent, says)
      },
      n => ["waiting again \{n}"],
    )
  })
}
