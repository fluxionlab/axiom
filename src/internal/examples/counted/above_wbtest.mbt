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
struct Marks {
  many : @m.Field[Marks, Int64, @m.Told]
  zones : @m.Appends[Marks, Zone]
  signs : @m.Appends[Marks, Sign]
  boards : @m.Appends[Marks, Board]
}

///|
/// A zone of so many signs, each with a board below it.
let marks : @m.Interaction[Marks, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    zones: i.appends(zone),
    signs: i.appends(sign),
    boards: i.appends(board),
  },
  decide=(ctx, args, i) => {
    let at = zone_pen.numbered(ctx, i.zones, [zone.f.state.born(Open)])
    let out = [at.row()]
    for _ in 0L..<args[i.many] {
      let s = sign_pen.numbered(ctx, i.signs, [
        sign.f.zone.to(at.id()),
        sign.f.level.to(1L),
      ])
      out.append([s.row(), board_pen.row(i.boards, [board.f.sign.to(s.id())])])
    }
    out
  },
)

///|
struct Raises {
  zone : @m.Field[Raises, @m.Id[Zone], @m.Told]
}

///|
let raises : @m.Interaction[Raises, Unit, @m.System] = @m.interaction(
  "Raises",
  who=@m.system,
  outcome=@m.done(),
  i => { zone: i.arg_id("zone_id", zone.name, @m.anyones()), },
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
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(board.f.level, @m.lookup(board.f.sign.then(sign.f.level)))
    w.when_asked(raises, (i, _) => {
      [
        @m.each(
          sign,
          within=sign.f.zone,
          of=e => e[i.zone],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (s, _) => {
            @m.always(
              sign_pen.apply(s.set(sign.f.level, s[sign.f.level] + @m.lit(1L))),
            )
          },
        ),
      ]
    })
  },
)

///|
/// Many rows are changed, and below each is one that is asked what it now reads there.
async test "a check goes by what is read of the row above, and many of those change" {
  on_both(under => Yard::open(under, signs, []), async fn(yard) {
    takes_the_same(
      yard,
      "many rows change that others below them are checked by",
      async fn(many) {
        let at = yard.does(marks, yard.door.system("the yard"), [
            marks.f.many.to(many.to_int64()),
          ]).born[0].id
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(raises, yard.door.system("the yard"), [
              raises.f.zone.to(@m.Id::parse(at)),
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
