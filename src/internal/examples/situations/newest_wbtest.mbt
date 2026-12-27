// A row made in the same layer that a set would not change, but that takes one of the places where
// only so many are taken, or is the one there has to be.

///|
struct Tick {
  hall : @m.Field[Tick, @m.Id[Hall], @m.Link]
  k : @m.Field[Tick, Int64, @m.Fixed]
  st : @m.Field[Tick, St, @m.Staged]
}

///|
let tick_pen : @m.Pen[Tick] = @m.pen(@m.name("Tick"), c => {
  hall: c.refers("hall_id", hall.name),
  k: c.col("k", @m.int),
  st: c.state("st", all=all_st, born=[P, H]),
})

///|
let tick : @m.Entity[Tick] = tick_pen.entity()

///|
async fn ticks(
  name : String,
  expect : String,
  steps : Array[@m.Step[Push]],
  seeds : Array[(Int64, St)],
) -> Unit {
  let m = stools_module(steps, more=[tick.part()])
  came(name, expect, m, [("Tick", "\"k\", \"st\"")], async fn(t) {
    let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
    for s in seeds {
      ignore(
        t.seed(tick, [
          @trial.holds(tick.f.hall, id),
          @trial.holds(tick.f.k, s.0),
          @trial.holds(tick.f.st, s.1),
        ]),
      )
    }
    pushed(t, id, [1L])
  })
}

///|
async test "the newest one, if it is still open" {
  let f = tick.f
  let makes = (p : Int32?) => {
    @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, _) => {
      in_its_turn(
        tick_pen,
        p,
        @m.always(
          tick_pen.births(_ => {
            [f.hall.from(x.id()), f.k.from(@m.lit(9L)), f.st.born(H)]
          }),
        ),
      )
    })
  }
  let newest = (p : Int32?, must : Bool) => {
    @m.each(
      tick,
      within=f.hall,
      of=e => e[push_.f.hall],
      if_none=if must { Some(no) } else { None },
      where_=(_, _) => @m.lit(true),
      through=@m.only_first(1, by=f.k.falling()),
      rows=@m.WithNew,
      (x, _) => {
        in_its_turn(
          tick_pen,
          p,
          @m.when(
            x[f.st].among([P]),
            tick_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
          ).otherwise(@m.skip(why="not open")),
        )
      },
    )
  }
  ticks(
    "newest: made first, then looked at",
    "1 p, 9 h",
    [makes(Some(0)), newest(Some(1), false)],
    [(1L, P)],
  )
  ticks(
    "newest: looked at first, then made",
    "1 d, 9 h",
    [newest(Some(0), false), makes(Some(1))],
    [(1L, P)],
  )
  ticks(
    "newest: nothing is said",
    "needs an order",
    [makes(None), newest(None, false)],
    [(1L, P)],
  )
  ticks(
    "newest: nothing is said, listed the other way",
    "needs an order",
    [newest(None, false), makes(None)],
    [(1L, P)],
  )
  ticks(
    "there has to be one: made first",
    "9 h",
    [makes(Some(0)), newest(Some(1), true)],
    [],
  )
  ticks(
    "there has to be one: nothing is said",
    "needs an order",
    [makes(None), newest(None, true)],
    [],
  )
}

///|
struct Wall {
  x : @m.Field[Wall, Int64, @m.Mutable]
  last : @m.Field[Wall, Int64?, @m.Derived]
}

///|
let wall_pen : @m.Pen[Wall] = @m.pen(@m.name("Wall"), c => {
  x: c.mutable("x", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let wall : @m.Entity[Wall] = wall_pen.entity()

///|
/// A mark for each tick there is, all of the same day.
struct Chalk {
  wall : @m.Field[Chalk, @m.Id[Wall], @m.Link]
  tick : @m.Field[Chalk, @m.Id[Tick], @m.Link]
  day : @m.Field[Chalk, Int64, @m.Fixed]
  n : @m.Field[Chalk, Int64, @m.Fixed]
}

///|
let chalk_pen : @m.Pen[Chalk] = @m.pen(
  @m.name("Chalk"),
  c => {
    wall: c.refers("wall_id", wall.name),
    tick: c.refers("tick_id", tick.name),
    day: c.col("day", @m.int),
    n: c.col("n", @m.int),
  },
  keys=c => [@m.key([c.wall.col(), c.tick.col()], or_refuse=no)],
)

///|
let chalk : @m.Entity[Chalk] = chalk_pen.entity()

///|
struct Chalking {
  wall : @m.Field[Chalking, @m.Id[Wall], @m.Told]
  hall : @m.Field[Chalking, @m.Id[Hall], @m.Told]
}

///|
let chalking : @m.Interaction[Chalking, Unit, @m.System] = @m.interaction(
  "WriteChalks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    wall: i.arg_id("wall_id", wall.name, @m.anyones()),
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
  },
)

///|
/// Two rules take every tick, and make a mark along with that: whichever comes first to a tick makes it. The
/// wall looks at the last of its marks, and all are of the same day: their ids tell which it is. When a test
/// does it all once more the other way round, the other rule makes them, and they have the same ids again, so
/// that this is no sign of an order that nobody has said.
async test "of those that are alike the last is told by the ids, and that shows no order" {
  let writes = (i : Chalking, place : Int32?) => {
    @m.each(
      tick,
      within=tick.f.hall,
      of=e => e[i.hall],
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each makes its own"),
      (x, e) => {
        in_its_turn(
          tick_pen,
          place,
          @m.always(
            tick_pen.apply(x.moves(tick.f.st, from=[P], to=H, or_refuse=no), more=[
              chalk_pen.born(_ => {
                [
                  chalk.f.wall.from(e[i.wall]),
                  chalk.f.tick.from(x.id()),
                  chalk.f.day.from(@m.lit(1L)),
                  chalk.f.n.from(x[tick.f.k]),
                ]
              }),
            ]),
          ),
        )
      },
    )
  }
  let module_ = (places : (Int32?, Int32?)) => {
    stools_module(
      [],
      more=[tick.part(), wall.part(), chalk.part(), chalking.part()],
      wires=w => {
        w.compute(
          wall.f.last,
          @m.latest(
            chalk,
            by=chalk.f.wall,
            value=x => x[chalk.f.n],
            order=x => x[chalk.f.day],
            where_=_ => @m.lit(true),
          ),
        )
        w.when_asked(chalking, (i, _) => {
          [writes(i, places.0), writes(i, places.1)]
        })
      },
    )
  }
  let five = "1 1, 1 2, 1 3, 1 4, 1 5"
  for
    one in [
      (
        "two rules, five marks, nothing said",
        "needs an order",
        None,
        None,
        "WriteChalks#1 ; WriteChalks#2: Tick.st",
      ),
      ("two rules, five marks", five, Some(0), Some(1), ""),
      ("two rules, five marks, turned", five, Some(1), Some(0), ""),
    ] {
    came(
      one.0,
      one.1,
      module_((one.2, one.3)),
      [("Chalk", "\"day\", \"n\"")],
      asks=one.4,
      async fn(t) {
        let on = t.seed(wall, [@trial.holds(wall.f.x, 0L)])
        let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
        for k in 1L..<6L {
          ignore(
            t.seed(tick, [
              @trial.holds(tick.f.hall, id),
              @trial.holds(tick.f.k, k),
              @trial.holds(tick.f.st, P),
            ]),
          )
        }
        ignore(
          t
          .app()
          .dispatch(chalking, by=t.door().system("c"), [
            chalking.f.wall.to(on),
            chalking.f.hall.to(id),
          ]),
        )
      },
    )
  }
}

///|
struct Marking {
  wall : @m.Field[Marking, @m.Id[Wall], @m.Told]
  tick : @m.Field[Marking, @m.Id[Tick], @m.Told]
}

///|
let marking : @m.Interaction[Marking, Unit, @m.System] = @m.interaction(
  "MarkOne",
  who=@m.system,
  outcome=@m.done(),
  i => {
    wall: i.arg_id("wall_id", wall.name, @m.anyones()),
    tick: i.arg_id("tick_id", tick.name, @m.anyones()),
  },
)

///|
/// The same where two rules make sure of a mark: whichever comes first makes it, and the other finds it. There
/// is a mark of the same day already, so that the ids tell which of the two is the last.
async test "a row that two rules make sure of has the same id whichever makes it" {
  let f = chalk.f
  let sure = (i : Marking, place : Int32?) => {
    @m.at(
      chalk,
      e => {
        chalk_pen.or_born(
          [f.wall.matches(e[i.wall]), f.tick.matches(e[i.tick])],
          [f.day.from(@m.lit(1L)), f.n.from(@m.lit(2L))],
        )
      },
      (_, _) => {
        in_its_turn(chalk_pen, place, @m.always(@m.skip(why="it is there")))
      },
    )
  }
  // `along`: another wall is made along with it.
  let looks = (i : Marking, place : Int32?, along : Bool) => {
    @m.at(
      chalk,
      e => {
        let one = chalk_pen.born(_ => {
          [
            f.wall.from(e[i.wall]),
            f.tick.from(e[i.tick]),
            f.day.from(@m.lit(1L)),
            f.n.from(@m.lit(2L)),
          ]
        })
        let more = if along {
          [wall_pen.born(_ => [wall.f.x.from(@m.lit(7L))])]
        } else {
          []
        }
        @m.by_key(
          [f.wall.matches(e[i.wall]), f.tick.matches(e[i.tick])],
          missing=chalk_pen.apply(one, more~),
        )
      },
      (_, _) => {
        in_its_turn(chalk_pen, place, @m.always(@m.skip(why="it is there")))
      },
    )
  }
  let case = async fn(
    name : String,
    expect : String,
    asks : String,
    steps : (Marking) -> Array[@m.Step[Marking]],
  ) {
    let m = stools_module(
      [],
      more=[tick.part(), wall.part(), chalk.part(), marking.part()],
      wires=w => {
        w.compute(
          wall.f.last,
          @m.latest(chalk, by=f.wall, value=x => x[f.n], order=x => x[f.day], where_=_ => {
            @m.lit(true)
          }),
        )
        w.when_asked(marking, (i, _) => steps(i))
      },
    )
    // The ids are others each time.
    for _ in 0..<12 {
      came(
        name,
        expect,
        m,
        [("Chalk", "\"day\", \"n\""), ("Wall", "\"x\", 0")],
        asks~,
        async fn(t) {
          let on = t.seed(wall, [@trial.holds(wall.f.x, 0L)])
          let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
          let ticks = Array::makei(2, _ => None)
          for i in 0..<2 {
            ticks[i] = Some(
              t.seed(tick, [
                @trial.holds(tick.f.hall, id),
                @trial.holds(tick.f.k, i.to_int64()),
                @trial.holds(tick.f.st, P),
              ]),
            )
          }
          guard ticks is [Some(old), Some(new)] else { fail("no ticks") }
          ignore(
            t.seed(chalk, [
              @trial.holds(f.wall, on),
              @trial.holds(f.tick, old),
              @trial.holds(f.day, 1L),
              @trial.holds(f.n, 1L),
            ]),
          )
          ignore(
            t
            .app()
            .dispatch(marking, by=t.door().system("c"), [
              marking.f.wall.to(on),
              marking.f.tick.to(new),
            ]),
          )
        },
      )
    }
  }
  let meet = "MarkOne#1 ; MarkOne#2: which Chalk there are"
  let both = async fn(
    name : String,
    expect : String,
    a : (Marking, Int32?) -> @m.Step[Marking],
    b : (Marking, Int32?) -> @m.Step[Marking],
  ) {
    case("\{name}, nothing said", "needs an order", meet, i => {
      [a(i, None), b(i, None)]
    })
    case(name, expect, "", i => [a(i, Some(0)), b(i, Some(1))])
    case("\{name}, turned", expect, "", i => [a(i, Some(1)), b(i, Some(0))])
  }
  both("both by or_born", "1 1, 1 2 | 0 0", sure, sure)
  both("both by the key", "1 1, 1 2 | 0 0, 7 0", (i, p) => looks(i, p, true), (
    i,
    p,
  ) => looks(i, p, true))
  both("one by or_born, the other by the key", "1 1, 1 2 | 0 0", sure, (i, p) => {
    looks(i, p, false)
  })
}
