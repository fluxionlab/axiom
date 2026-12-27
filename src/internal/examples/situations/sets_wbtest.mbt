// What a set goes through when the rows that belong to it change in the same layer.

///|
struct Seat {
  cup : @m.Field[Seat, @m.Id[Cup], @m.Link]
  k : @m.Field[Seat, Int64, @m.Fixed]
  n : @m.Field[Seat, Int64, @m.Mutable]
  st : @m.Field[Seat, St, @m.Staged]
}

///|
let seat__pen : @m.Pen[Seat] = @m.pen(@m.name("Seat"), c => {
  cup: c.refers("cup_id", cup.name),
  k: c.col("k", @m.int),
  n: c.mutable("n", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let seat_ : @m.Entity[Seat] = seat__pen.entity()

///|
/// `seats`: k and n of each that is there. What is there afterwards: k, n and the state.
async fn seats_case(
  name : String,
  expect : String,
  steps : Array[On],
  by : Array[Int64],
  seats : Array[(Int64, Int64)],
  asks~ : String = "",
) -> Unit {
  let m = @m.module_(
    "seats",
    [cup.part(), poke.part(), seat_.part(), poke_all.part()],
    wires=w => w.on(poke.born(), steps),
  )
  let cols = "\"k\", \"n\", \"st\""
  came(name, expect, m, [("Seat", cols)], asks~, async fn(t) {
    let id = t.seed(cup, [
      @trial.holds(cup.f.n, 0L),
      @trial.holds(cup.f.a, 0L),
      @trial.holds(cup.f.b, 0L),
      @trial.holds(cup.f.on, false),
      @trial.holds(cup.f.walk, WA),
    ])
    for one in seats {
      ignore(
        t.seed(seat_, [
          @trial.holds(seat_.f.cup, id),
          @trial.holds(seat_.f.k, one.0),
          @trial.holds(seat_.f.n, one.1),
          @trial.holds(seat_.f.st, P),
        ]),
      )
    }
    poked(t, id, by)
  })
}

///|
fn through(
  where_ : (@m.Raw[Seat, Poke]) -> @m.Expr[Seat, Poke, Bool],
  cases : (@m.Host[Seat, Poke], @m.Event[Seat, Poke]) -> @m.Cases[Seat, Poke],
  take? : Int32,
  turn~ : (@m.Event[Seat, Poke], @m.Cases[Seat, Poke]) -> @m.Cases[Seat, Poke] = (
    _,
    cases,
  ) => cases,
) -> On {
  @m.each(
    seat_,
    within=seat_.f.cup,
    of=e => e[poke.f.cup],
    if_none=None,
    where_=(d, _) => where_(d),
    through=match take {
      Some(n) => @m.only_first(n, by=seat_.f.k.rising())
      None => seat__pen.rows_in_turn(by=[seat_.f.k.rising()])
    },
    rows=@m.WithNew,
    (x, e) => turn(e, cases(x, e)),
  )
}

///|
async test "sets whose rows change in the same layer" {
  let f = seat_.f
  let makes = (place : Int32) => {
    on_cup((x, _) => {
      seat__pen.in_turn(
        place~,
        @m.always(
          seat__pen.births(_ => {
            [
              f.cup.from(x.id()),
              f.k.from(@m.lit(9L)),
              f.n.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        ),
      )
    })
  }
  let all = (place : Int32) => {
    through(_ => @m.lit(true), (x, _) => {
      seat__pen.in_turn(
        place~,
        @m.always(seat__pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))),
      )
    })
  }
  // A rule before it makes a row that belongs to the set: whether it is in the set goes by the order.
  seats_case(
    "one is made, then all are gone through",
    "1 1 p, 9 1 p",
    [makes(0), all(1)],
    [1L],
    [(1L, 0L)],
  )
  seats_case(
    "all are gone through, then one is made",
    "1 1 p, 9 0 p",
    [all(0), makes(1)],
    [1L],
    [(1L, 0L)],
  )
  // The same business, with the condition on the arm and on the set. Two causes, one rule: whoever was first is first.
  let as_told = (e : @m.Event[Seat, Poke], cases : @m.Cases[Seat, Poke]) => {
    seat__pen.in_turn(by=[e[poke.f.nth].first_least()], cases)
  }
  let unsaid = (_ : @m.Event[Seat, Poke], cases : @m.Cases[Seat, Poke]) => cases
  let twice = async fn(
    name : String,
    at : String,
    expect : String,
    seats : Array[(Int64, Int64)],
    rule : (
      (@m.Event[Seat, Poke], @m.Cases[Seat, Poke]) -> @m.Cases[Seat, Poke],
    ) -> On,
  ) {
    seats_case(name, expect, [rule(as_told)], [1L, 1L], seats)
    seats_case(
      "\{name}, nothing said",
      "needs an order",
      [rule(unsaid)],
      [1L, 1L],
      seats,
      asks="seats: Poke born#1 ; itself, for two causes: \{at}",
    )
  }
  twice(
    "plus one up to three, twice, asked on the arm",
    "Seat.n",
    "1 3 p",
    [(1L, 2L)],
    turn => {
      through(
        _ => @m.lit(true),
        (x, _) => {
          @m.when(
            x[f.n].less(@m.lit(3L)),
            seat__pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))),
          ).otherwise(@m.skip(why="full"))
        },
        turn~,
      )
    },
  )
  twice(
    "plus one up to three, twice, asked on the set",
    "Seat.n",
    "1 3 p",
    [(1L, 2L)],
    turn => {
      through(
        x => x[f.n].less(@m.lit(3L)),
        (x, _) => @m.always(seat__pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))),
        turn~,
      )
    },
  )
  // Each takes the first that is free: the second sees what the first has done.
  twice(
    "each of two takes the first free seat",
    "Seat.st",
    "1 0 h, 2 0 h",
    [(1L, 0L), (2L, 0L)],
    turn => {
      through(
        x => x[f.st].among([P]),
        (x, _) => {
          @m.always(
            seat__pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
          )
        },
        take=1,
        turn~,
      )
    },
  )
}

///|
/// Two rules, each from its own side, that call off the same trip for the same reason: whichever is
/// first, it comes to the same. It is said all the same. Asked on the arm, and left to the move itself.
async test "called off for one reason from two sides" {
  let off = (strict : Bool, places : (Int32?, Int32?)) => {
    (w : @m.Wiring) => {
      w.when_asked(ban, (i, _) => {
        [
          @m.at(left_, e => @m.by_id(e[i.l]), (x, _) => {
            @m.always(
              left__pen.apply(x.moves(left_.f.st, from=[P], to=H, or_refuse=no)),
            )
          }),
          @m.at(right_, e => @m.by_id(e[i.r]), (x, _) => {
            @m.always(
              right__pen.apply(
                x.moves(right_.f.st, from=[P], to=H, or_refuse=no),
              ),
            )
          }),
        ]
      })
      w.on(left_.f.st.enters(H), [
        call_off(e => e[left_.f.trip], 1L, places.0, strict~),
      ])
      w.on(right_.f.st.enters(H), [
        call_off(e => e[right_.f.trip], 1L, places.1, strict~),
      ])
    }
  }
  for strict in [true, false] {
    let how = if strict { "left to the move" } else { "asked on the arm" }
    for places in [(0, 1), (1, 0)] {
      banned(
        "one reason from two sides, \{how}",
        "d 1",
        P,
        off(strict, (Some(places.0), Some(places.1))),
      )
    }
    banned(
      "one reason from two sides, \{how}, nothing said",
      "needs an order",
      P,
      off(strict, (None, None)),
      asks="ban: Left.st enters h#1 ; ban: Right.st enters h#1: Trip.st, Trip.why",
    )
  }
}

///|
/// Two at the same place that meet only once a third, before both, has done its part.
async test "they meet only when it is their turn" {
  let f = cup.f
  let z = on_cup((x, _) => {
    cup_pen.in_turn(place=0, @m.always(cup_pen.apply(x.set(f.n, @m.lit(5L)))))
  })
  let x_ = on_cup((x, _) => {
    cup_pen.in_turn(
      place=1,
      @m.when(x[f.n].more(@m.lit(3L)), cup_pen.apply(x.set(f.a, @m.lit(1L)))).otherwise(
        @m.skip(why="not yet"),
      ),
    )
  })
  let y_ = on_cup((x, _) => {
    cup_pen.in_turn(place=1, @m.always(cup_pen.apply(x.set(f.a, x[f.n]))))
  })
  cup_case(
    "they meet only after the one before them, one listed first",
    [z, x_, y_],
    [1L],
    "needs an order",
  )
  cup_case(
    "they meet only after the one before them, the other listed first",
    [z, y_, x_],
    [1L],
    "needs an order",
  )
}
