// A row made in the same layer that a set would not change, but that takes one of the places where
// only so many are taken, or is the one there has to be.

///|
struct Tick {
  hall : @m.Field[Tick, @m.Id[Hall], @m.Link]
  k : @m.Field[Tick, Int64, @m.Fixed]
  st : @m.Field[Tick, St, @m.Staged]
}

///|
let tick : @m.Entity[Tick] = @m.entity(@m.name("Tick"), c => {
  hall: c.refers("hall_id", hall.name),
  k: c.col("k", @m.int),
  st: c.state("st", all=all_st, born=[P, H]),
})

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
    let s = @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, _) => {
      @m.always(
        @m.apply(
          @m.born(tick, _ => {
            [f.hall.from(x.id()), f.k.from(@m.lit(9L)), f.st.born(H)]
          }),
        ),
      )
    })
    at_place(s, p, hall)
  }
  let newest = (p : Int32?, must : Bool) => {
    at_place(
      @m.each(
        tick,
        within=f.hall,
        of=e => e[push_.f.hall],
        if_none=if must { Some(no) } else { None },
        where_=(_, _) => @m.lit(true),
        order_by=[f.k.falling()],
        take=1,
        rows=@m.WithNew,
        (x, _) => {
          @m.when(
            x[f.st].among([P]),
            @m.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
          ).otherwise(@m.skip(why="not open"))
        },
      ),
      p,
      tick,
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
