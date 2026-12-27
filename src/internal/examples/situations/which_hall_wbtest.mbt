// A row is made of which it cannot be told beforehand to which hall it belongs, and somebody reads the total
// of a hall. If the one that makes it meets another, it is where the other changes something: a third hall,
// whose total one of them reads, has nothing to do with it.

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
      (x, _) => @m.always(does(x)),
    )
  }
  let sum = f.hall.then(hall.f.sum)
  let adds = (k : Int64, on : @m.Field[Halls, @m.Id[Hall], @m.Told]) => {
    the(k, on, x => stool_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
  }
  let tells = the(3L, h.other, x => makes_another(x, x.set(f.m, x[sum])))
  let two = (a : @m.Step[Halls], b : @m.Step[Halls]) => {
    (w : @m.Wiring) => w.when_asked(halls, (_, _) => [a, b])
  }
  // At the start it is not known that these are two halls.
  let apart = at_the_start("1 6 0, 3 4 6, 4 2 0, 13 1 0 | 1 6, 2 7")
  let name = "one changes something in the one hall, and the other makes a stool and reads"
  in_halls("\{name}", apart, two(adds(1L, h.hall), tells), ask_halls)
  in_halls("\{name}, turned", apart, two(tells, adds(1L, h.hall)), ask_halls)
  let name = "both in the hall whose total is read"
  in_halls(name, "needs an order", two(adds(4L, h.other), tells), ask_halls)
  in_halls(
    "\{name}, turned",
    "needs an order",
    two(tells, adds(4L, h.other)),
    ask_halls,
  )
}

///|
/// The rows of a set are gone through in no order. One of them makes a stool in a hall that cannot be told, and
/// the other in one that can.
async test "a total of a hall in which no two rows of a set change anything" {
  let f = stool.f
  let h = halls.f
  let sum = f.hall.then(hall.f.sum)
  let set = (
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
  in_halls(
    "one set, and one row of it makes a stool in the one hall",
    at_the_start("1 5 0, 3 4 1, 4 2 6, 13 1 0, 24 1 0 | 1 6, 2 7"),
    set((_, e) => e[h.hall]),
    ask_halls,
  )
  in_halls(
    "one set, and both make one in the hall whose total is read",
    "needs an order",
    set((x, _) => x[f.hall]),
    ask_halls,
  )
}
