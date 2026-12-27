// How many of a choir have a name is counted. A decision goes by that number, and in the same dispatch one of them is
// erased, so that he has none any more.

///|
enum Standing {
  Welcome
  Left
}

///|
impl @m.Choice for Standing with fn text(self) {
  match self {
    Welcome => "welcome"
    Left => "left"
  }
}

///|
impl @m.State for Standing with fn next(self) {
  match self {
    Welcome => [Left]
    Left => []
  }
}

///|
struct Choir {
  named : @m.Field[Choir, Int64, @m.Derived]
  welcome : @m.Field[Choir, Int64, @m.Derived]
}

///|
/// `checks`: how many may be in it at the most is asked when all is done.
fn choir_with(checks : Bool) -> @m.Pen[Choir] {
  @m.pen(
    @m.name("Choir"),
    c => {
      named: c.derived("named", @m.int),
      welcome: c.derived("welcome", @m.int),
    },
    checks=c => {
      if checks {
        [@m.check(x => x[c.named].at_most(@m.lit(100L)), or_refuse=no)]
      } else {
        []
      }
    },
  )
}

///|
let choir : @m.Entity[Choir] = choir_with(false).entity()

///|
let choir_asked : @m.Entity[Choir] = choir_with(true).entity()

///|
struct Singer {
  choir : @m.Field[Singer, @m.Id[Choir], @m.Link]
  name : @m.Field[Singer, @m.Personal[String], @m.Fixed]
  standing : @m.Field[Singer, Standing, @m.Staged]
}

///|
let singer_pen : @m.Pen[Singer] = @m.pen(@m.name("Singer"), c => {
  choir: c.refers("choir_id", choir.name),
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=20)))),
  standing: c.erases(c.state("standing", all=[Welcome, Left], born=[Welcome]), on=[
    Left,
  ]),
})

///|
let singer : @m.Entity[Singer] = singer_pen.entity()

///|
struct Farewell {
  choir : @m.Field[Farewell, @m.Id[Choir], @m.Link]
  singer : @m.Field[Farewell, @m.Id[Singer], @m.Link]
  were : @m.Field[Farewell, Int64, @m.Fixed]
}

///|
let farewell_pen : @m.Pen[Farewell] = @m.pen(@m.name("Farewell"), c => {
  choir: c.refers("choir_id", choir.name),
  singer: c.refers("singer_id", singer.name),
  were: c.col("were", @m.int),
})

///|
let farewell : @m.Entity[Farewell] = farewell_pen.entity()

///|
struct Parts {
  choir : @m.Field[Parts, @m.Id[Choir], @m.Told]
  singer : @m.Field[Parts, @m.Id[Singer], @m.Told]
  choirs : @m.Protects[Parts, Choir]
  rows : @m.Appends[Parts, Farewell]
  no : @m.Refuses[Parts]
}

///|
/// It goes by how many there are, by that count. `as_read`: and says that the number from before is the one.
fn parts_by(
  of : @m.Field[Choir, Int64, @m.Derived],
  as_read : Bool,
) -> @m.Interaction[Parts, Unit, @m.System] {
  @m.interaction(
    "Parts",
    who=@m.system,
    outcome=@m.done(),
    i => {
      choir: i.arg_id("choir_id", choir.name, @m.anyones()),
      singer: i.arg_id(
        "singer_id",
        singer.name,
        @m.anyones().on_its_own(why="any of them"),
      ),
      choirs: i.protects(choir, _ => {
        [
          if as_read {
            of.as_read(why="how many there were before he left")
          } else {
            of.col()
          },
        ]
      }),
      rows: i.appends_one(farewell),
      no: i.refuses(no),
    },
    decide=(ctx, args, i) => {
      guard ctx.one(i.choirs, args[i.choir]) is Some(row) else {
        raise ctx.refuse(i.no)
      }
      [
        farewell_pen.row(i.rows, [
          farewell.f.choir.to(args[i.choir]),
          farewell.f.singer.to(args[i.singer]),
          farewell.f.were.to(row[of]),
        ]),
      ]
    },
  )
}

///|
/// A choir in which whoever has a farewell leaves, and is erased.
fn choirs(
  parts : @m.Interaction[Parts, Unit, @m.System],
  of : @m.Entity[Choir],
) -> Array[@m.Module] {
  [
    @m.module_(
      "choirs",
      [of.part(), singer.part(), farewell.part(), parts.part()],
      wires=w => {
        let by = singer.f.choir
        w.compute(
          choir.f.named,
          @m.count(singer, by~, where_=s => {
            s[singer.f.name]
            .or_erased(@m.lit("nobody"))
            .equals(@m.lit("nobody"))
            .negate()
          }),
        )
        w.compute(
          choir.f.welcome,
          @m.count(singer, by~, where_=s => {
            s[singer.f.standing].among([Welcome])
          }),
        )
        w.on(farewell.born(), [
          @m.at(singer, e => @m.by_id(e[farewell.f.singer]), (s, e) => {
            singer_pen.in_turn(
              by=[e[farewell.f.were].first_least()],
              @m.always(
                singer_pen.apply(
                  s.moves(
                    singer.f.standing,
                    from=[Welcome],
                    to=Left,
                    or_refuse=no,
                  ),
                ),
              ),
            )
          }),
        ])
      },
    ),
  ]
}

///|
async test "a decision goes by how many there are, and by the erasing of one of them there are fewer" {
  let (named, welcome) = (choir.f.named, choir.f.welcome)
  // What it goes by, who leaves, and by whom it is seen that the number is another by the end.
  let ways : Array[
    (
      String,
      @m.Entity[Choir],
      @m.Field[Choir, Int64, @m.Derived],
      Bool,
      String,
      String?,
    ),
  ] = [
    ("by_standing", choir, welcome, false, "Ann", Some("Farewell born#1")),
    ("by_name", choir, named, false, "Ann", Some("the erasing")),
    // He was not counted among them.
    ("by_no_name", choir, named, false, "nobody", None),
    // It is said to be right, or a check that refuses asks for it when all is done.
    ("as_read", choir, named, true, "Ann", None),
    ("asked_again", choir_asked, named, false, "Ann", None),
  ]
  for one in ways {
    let (name, of, by_which, as_read, who, seen) = one
    let parts = parts_by(by_which, as_read)
    on_new("choirs_\{name}", choirs(parts, of), async fn(t, by) {
      let c = t.seed(choir, [])
      let joins = (name : String) => {
        t.seed(singer, [
          @trial.holds(singer.f.choir, c),
          @trial.holds(singer.f.name, @m.Personal::of(name)),
          @trial.holds(singer.f.standing, Welcome),
        ])
      }
      let leaves = joins(who)
      ignore(joins("Bea"))
      let were = t.row(choir, c).unwrap()[named]
      let said = said_by(() => {
        ignore(
          t
          .app()
          .dispatch(parts, by~, [parts.f.choir.to(c), parts.f.singer.to(leaves)]),
        )
      })
      let row = t.row(choir, c).unwrap()
      match seen {
        Some(whom) => {
          assert_true(
            said.contains("it went by Choir ") && said.contains(whom),
            msg="\{name}: \{said}",
          )
          assert_eq((name, row[named], row[welcome]), (name, were, 2L))
        }
        None =>
          assert_eq(
            (name, said, row[named], row[welcome]),
            (name, "done", 1L, 1L),
          )
      }
    })
  }
}
