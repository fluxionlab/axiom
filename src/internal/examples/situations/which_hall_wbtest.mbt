// A row is made of which it cannot be told beforehand to which hall it belongs, and somebody reads the total
// of a hall. Whether the two have to do with one hall is not asked at the start: both have to do with the one column, so
// it is said who is first. What it comes to is the same either way where the hall is another.

///|
struct Halls {
  hall : @m.Field[Halls, @m.Id[Hall], @m.Told]
  other : @m.Field[Halls, @m.Id[Hall], @m.Told]
}

///|
let halls : @m.Interaction[Halls, Unit, @m.System] = @m.interaction(
  "Halls",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    other: i.arg_id("other_id", hall.name, @m.anyones()),
  },
)

///|
/// Two halls: the stool 1 with 5 in the first, and the stools 3 and 4 with 4 and 2 in the other.
async fn in_halls(
  name : String,
  expect : String,
  wires : (@m.Wiring) -> Unit,
  go : async (@trial.Trial, @m.Id[Hall], @m.Id[Hall]) -> Unit,
) -> Unit {
  came(
    name,
    expect,
    stools_module([], more=[halls.part()], wires~),
    [("Stool", "\"k\", \"n\", \"m\""), ("Hall", "\"most\", \"sum\"")],
    async fn(t) {
      let one = t.seed(hall, [@trial.holds(hall.f.most, 1L)])
      let other = t.seed(hall, [@trial.holds(hall.f.most, 2L)])
      for its in [(one, 1L, 5L), (other, 3L, 4L), (other, 4L, 2L)] {
        ignore(
          t.seed(stool, [
            @trial.holds(stool.f.hall, its.0),
            @trial.holds(stool.f.k, its.1),
            @trial.holds(stool.f.n, its.2),
            @trial.holds(stool.f.m, 0L),
            @trial.holds(stool.f.st, P),
          ]),
        )
      }
      go(t, one, other)
    },
  )
}

///|
/// Along with a change of a stool another is made in its hall. That it is this hall is told by the row as it
/// has become, and so it cannot be told beforehand.
fn[E] makes_another(
  x : @m.Host[Stool, E],
  what : @m.Effect[Stool, E],
) -> @m.Then[Stool, E] {
  let f = stool.f
  stool_pen.apply(what, more=[
    stool_pen.born(after => {
      [
        f.hall.from(after[f.hall]),
        f.k.from(x[f.k] + @m.lit(10L)),
        f.n.from(@m.lit(1L)),
        f.m.from(@m.lit(0L)),
        f.st.born(P),
      ]
    }),
  ])
}

///|
/// One more stool, and here it is known beforehand in which hall.
fn[E] one_more(
  x : @m.Host[Stool, E],
  on : @m.Expr[Stool, E, @m.Id[Hall]],
) -> @m.Effect[Stool, E] {
  let f = stool.f
  stool_pen.born(_ => {
    [
      f.hall.from(on),
      f.k.from(x[f.k] + @m.lit(20L)),
      f.n.from(@m.lit(1L)),
      f.m.from(@m.lit(0L)),
      f.st.born(P),
    ]
  })
}

///|
async fn ask_halls(
  t : @trial.Trial,
  one : @m.Id[Hall],
  other : @m.Id[Hall],
) -> Unit {
  ignore(
    t
    .app()
    .dispatch(halls, by=t.door().system("c"), [
      halls.f.hall.to(one),
      halls.f.other.to(other),
    ]),
  )
}

///|
async test "a total of a hall in which neither of the two changes anything" {
  let f = stool.f
  let h = halls.f
  let the = (
    k : Int64,
    on : @m.Field[Halls, @m.Id[Hall], @m.Told],
    place : Int32?,
    does : (@m.Host[Stool, Halls]) -> @m.Then[Stool, Halls],
  ) => {
    @m.at(
      stool,
      e => {
        @m.by_key(
          [f.hall.matches(e[on]), f.k.matches(@m.lit(k))],
          missing=@m.skip(why="it is not there"),
        )
      },
      (x, _) => in_its_turn(stool_pen, place, @m.always(does(x))),
    )
  }
  let sum = f.hall.then(hall.f.sum)
  let adds = (
    k : Int64,
    on : @m.Field[Halls, @m.Id[Hall], @m.Told],
    place : Int32?,
  ) => the(k, on, place, x => stool_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
  let tells = (place : Int32?) => {
    the(3L, h.other, place, x => makes_another(x, x.set(f.m, x[sum])))
  }
  let apart = "1 6 0, 3 4 6, 4 2 0, 13 1 0 | 1 6, 2 7"
  for
    one in [
      (
        "one changes something in the one hall, and the other makes a stool and reads",
        1L,
        h.hall,
        apart,
        apart,
      ),
      (
        "both in the hall whose total is read",
        4L,
        h.other,
        "1 5 0, 3 4 7, 4 3 0, 13 1 0 | 1 5, 2 8",
        "1 5 0, 3 4 6, 4 3 0, 13 1 0 | 1 5, 2 8",
      ),
    ] {
    let (name, k, on, adds_first, tells_first) = one
    for
      said in (
        [
          (None, None, "needs an order"),
          (Some(0), Some(1), adds_first),
          (Some(1), Some(0), tells_first),
        ] : Array[(Int32?, Int32?, String)]) {
      for turned in [false, true] {
        in_halls(
          "\{name}: \{@debug.to_string(said.0)}\{if turned { ", turned" } else { "" }}",
          said.2,
          w => {
            w.when_asked(halls, (_, _) => {
              let both = [adds(k, on, said.0), tells(said.1)]
              if turned {
                both.rev_in_place()
              }
              both
            })
          },
          ask_halls,
        )
      }
    }
  }
}

///|
/// One row of a set makes a stool in a hall that cannot be told, and the other in one that can. The other reads the total,
/// which is one more where the first has had its turn.
async test "a total that one row of a set moves and another reads" {
  let f = stool.f
  let h = halls.f
  let sum = f.hall.then(hall.f.sum)
  let set = (
    through : @m.Through[Stool]?,
    on : (@m.Host[Stool, Halls], @m.Event[Stool, Halls]) -> @m.Expr[
      Stool,
      Halls,
      @m.Id[Hall],
    ],
  ) => {
    (w : @m.Wiring) => {
      w.when_asked(halls, (_, _) => {
        [
          @m.each(
            stool,
            of=e => e[h.other],
            within=f.hall,
            where_=(_, _) => @m.lit(true),
            rows=@m.OnlyOld,
            through?,
            (x, e) => {
              @m.when(
                x[f.k].equals(@m.lit(3L)),
                makes_another(x, x.set(f.m, @m.lit(1L))),
              ).otherwise(
                stool_pen.apply(x.set(f.m, x[sum]), more=[one_more(x, on(x, e))]),
              )
            },
          ),
        ]
      })
    }
  }
  for
    one in [
      (None, None),
      (Some(stool_pen.rows_in_turn(by=[f.k.rising()])), Some(7)),
      (Some(stool_pen.rows_in_turn(by=[f.k.falling()])), Some(6)),
    ] {
    let said = (ends : String) => {
      match one.1 {
        None => "needs an order"
        Some(read) => "1 5 0, 3 4 1, 4 2 \{read}, 13 1 0, 24 1 0 | \{ends}"
      }
    }
    in_halls(
      "one set, and one row of it makes a stool in the one hall",
      said("1 6, 2 7"),
      set(one.0, (_, e) => e[h.hall]),
      ask_halls,
    )
    in_halls(
      "one set, and both make one in the hall whose total is read",
      said("1 5, 2 8"),
      set(one.0, (x, _) => x[f.hall]),
      ask_halls,
    )
  }
}
