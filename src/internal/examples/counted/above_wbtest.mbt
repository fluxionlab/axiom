// What is asked of many rows when all is done, and each time something of another row, one above or one below, tells.

///|
struct Zone {
  state : @m.Field[Zone, Phase, @m.Staged]
}

///|
let zone_pen : @m.Pen[Zone] = @m.pen(@m.name("Zone"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let zone : @m.Entity[Zone] = zone_pen.entity()

///|
struct Sign {
  zone : @m.Field[Sign, @m.Id[Zone], @m.Link]
  level : @m.Field[Sign, Int64, @m.Mutable]
}

///|
let sign_pen : @m.Pen[Sign] = @m.pen(@m.name("Sign"), c => {
  zone: c.refers("zone_id", zone.name),
  level: c.mutable("level", @m.int),
})

///|
let sign : @m.Entity[Sign] = sign_pen.entity()

///|
struct Board {
  sign : @m.Field[Board, @m.Id[Sign], @m.Link]
  level : @m.Field[Board, Int64, @m.Derived]
}

///|
/// What its sign says is asked of the board whenever the sign says something else.
let board_pen : @m.Pen[Board] = @m.pen(
  @m.name("Board"),
  c => {
    sign: c.refers("sign_id", sign.name),
    level: c.derived("level", @m.int),
  },
  checks=c => [@m.check(h => h[c.level].at_most(@m.lit(9L)), or_refuse=full)],
)

///|
let board : @m.Entity[Board] = board_pen.entity()

///|
struct Flag {
  zone : @m.Field[Flag, @m.Id[Zone], @m.Link]
  next : @m.Field[Flag, @m.Id[Sign], @m.Link]
  now : @m.Field[Flag, @m.Points[Sign]?, @m.Kept]
}

///|
/// It is turned to the sign it is to show next.
let flag_pen : @m.Pen[Flag] = @m.pen(@m.name("Flag"), c => {
  zone: c.refers("zone_id", zone.name),
  next: c.refers("next_id", sign.name),
  now: c.kept(
    "now_id",
    @m.opt(@m.points_to(sign.name, why="it is turned from one to the next")),
    starts=None,
  ),
})

///|
let flag : @m.Entity[Flag] = flag_pen.entity()

///|
struct Marks {
  many : @m.Field[Marks, Int64, @m.Told]
  zones : @m.Appends[Marks, Zone]
  signs : @m.Appends[Marks, Sign]
  boards : @m.Appends[Marks, Board]
  flags : @m.Appends[Marks, Flag]
}

///|
/// A zone of so many signs, each with a board below it and a flag that is to show it.
let marks : @m.Interaction[Marks, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    zones: i.appends(zone),
    signs: i.appends(sign),
    boards: i.appends(board),
    flags: i.appends(flag),
  },
  decide=(ctx, args, i) => {
    let at = zone_pen.numbered(ctx, i.zones, [zone.f.state.born(Open)])
    let out = [at.row()]
    for _ in 0L..<args[i.many] {
      let s = sign_pen.numbered(ctx, i.signs, [
        sign.f.zone.to(at.id()),
        sign.f.level.to(1L),
      ])
      out.append([
        s.row(),
        board_pen.row(i.boards, [board.f.sign.to(s.id())]),
        flag_pen.row(i.flags, [flag.f.zone.to(at.id()), flag.f.next.to(s.id())]),
      ])
    }
    out
  },
)

///|
struct Raises {
  zone : @m.Field[Raises, @m.Id[Zone], @m.Told]
  all : @m.ProtectsSet[Raises, Flag, Zone]?
}

///|
/// `looks`: it has a decision that goes by all flags of the zone, and is then gone through once before anything is
/// held.
fn about_zone(
  name : String,
  looks : Bool,
) -> @m.Interaction[Raises, Unit, @m.System] {
  let asks = (i : @m.Asks[Raises, @m.System]) => {
    zone: i.arg_id("zone_id", zone.name, @m.anyones()),
    all: if looks {
      Some(
        i.protects_set(
          flag,
          within=x => x.zone,
          may_grow="all are there from the beginning",
          x => [x.next.col()],
        ),
      )
    } else {
      None
    },
  }
  if looks {
    @m.interaction(name, who=@m.system, outcome=@m.done(), asks, decide=(
      ctx,
      args,
      i,
    ) => {
      if i.all is Some(all) {
        ignore(ctx.all(all, args[i.zone]))
      }
      []
    })
  } else {
    @m.interaction(name, who=@m.system, outcome=@m.done(), asks)
  }
}

///|
let raises : @m.Interaction[Raises, Unit, @m.System] = about_zone(
  "Raises", false,
)

///|
let looks_and_raises : @m.Interaction[Raises, Unit, @m.System] = about_zone(
  "LooksAndRaises", true,
)

///|
let shows_next : @m.Interaction[Raises, Unit, @m.System] = about_zone(
  "ShowsNext", false,
)

///|
let looks_and_shows : @m.Interaction[Raises, Unit, @m.System] = about_zone(
  "LooksAndShows", true,
)

///|
let signs : @m.Module = @m.module_(
  "signs",
  [
    zone.part(),
    sign.part(),
    board.part(),
    marks.part(),
    raises.part(),
    looks_and_raises.part(),
    flag.part(),
    shows_next.part(),
    looks_and_shows.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(board.f.level, @m.lookup(board.f.sign.then(sign.f.level)))
    for one in [shows_next, looks_and_shows] {
      w.when_asked(one, (i, _) => {
        [
          @m.each(
            flag,
            within=flag.f.zone,
            of=e => e[i.zone],
            missing=not_found,
            where_=(_, _) => @m.lit(true),
            (x, _) => {
              @m.always(
                flag_pen.apply(
                  x.set(flag.f.now, @m.some(x[flag.f.next].pointer())),
                ),
              )
            },
          ),
        ]
      })
    }
    for one in [raises, looks_and_raises] {
      w.when_asked(one, (i, _) => {
        [
          @m.each(
            sign,
            within=sign.f.zone,
            of=e => e[i.zone],
            missing=not_found,
            where_=(_, _) => @m.lit(true),
            (s, _) => {
              @m.always(
                sign_pen.apply(
                  s.set(sign.f.level, s[sign.f.level] + @m.lit(1L)),
                ),
              )
            },
          ),
        ]
      })
    }
  },
)

///|
/// Many rows are changed, and below each is one that is asked what it now reads there.
async test "a check goes by what is read of the row above, and many of those change" {
  raised(raises, "many rows change that others below them are checked by")
}

///|
async test "the same, by a decision that has looked first" {
  raised(
    looks_and_raises, "many rows change that others are checked by, looked at first",
  )
}

///|
async fn raised(
  by : @m.Interaction[Raises, Unit, @m.System],
  what : String,
) -> Unit {
  on_both(under => Yard::open(under, signs, []), async fn(yard) {
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let at = yard.does(marks, yard.door.system("the yard"), [
            marks.f.many.to(many.to_int64()),
          ]).born[0].id
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(by, yard.door.system("the yard"), [
              by.f.zone.to(@m.Id::parse(at)),
            ]),
          )
        })
        guard yard.watched.under.query(
            "SELECT 'at two ' || count(*) FROM \"Sign\" WHERE \"zone_id\" = '\{at}' AND \"level\" = 2",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("nothing is said")
        }
        (sent, says)
      },
      n => ["at two \{n}"],
    )
  })
}

///|
/// Each of many rows is turned to another row, which nobody has read: it has to be there.
async test "each of many is made to point at another row" {
  turned(shows_next, "each of many rows is made to point at another")
}

///|
async test "each is made to point at another row, by a decision that has looked first" {
  turned(looks_and_shows, "each is made to point at another, looked at first")
}

///|
async fn turned(
  by : @m.Interaction[Raises, Unit, @m.System],
  what : String,
) -> Unit {
  on_both(under => Yard::open(under, signs, []), async fn(yard) {
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let system = yard.door.system("the yard")
        let at = yard.does(marks, system, [marks.f.many.to(many.to_int64())]).born[0].id
        let sent = yard.watched.during(() => {
          ignore(yard.does(by, system, [by.f.zone.to(@m.Id::parse(at))]))
        })
        guard yard.watched.under.query(
            "SELECT 'turned ' || count(*) FROM \"Flag\" WHERE \"zone_id\" = '\{at}' AND \"now_id\" = \"next_id\"",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("nothing is said")
        }
        (sent, says)
      },
      n => ["turned \{n}"],
    )
  })
}
