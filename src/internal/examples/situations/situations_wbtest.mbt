// Several causes at once, or one cause that sets off several rules: who sees what the others have
// done, and where an order has to be said. Each is one situation out of the ones the layers were
// thought out with; those about a single row are in `cups_wbtest.mbt`.

///|
struct Acc {
  cap : @m.Field[Acc, Int64, @m.Fixed]
  held : @m.Field[Acc, Int64, @m.Derived]
  bal : @m.Field[Acc, Int64, @m.Derived]
  st : @m.Field[Acc, St, @m.Staged]
}

///|
let acc_pen : @m.Pen[Acc] = @m.pen(@m.name("Acc"), c => {
  cap: c.col("cap", @m.int),
  held: c.derived("held", @m.int),
  bal: c.derived("bal", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let acc : @m.Entity[Acc] = acc_pen.entity()

///|
struct Ent {
  acc : @m.Field[Ent, @m.Id[Acc], @m.Link]
  amount : @m.Field[Ent, Int64, @m.Fixed]
  after : @m.Field[Ent, Int64, @m.Fixed]
  st : @m.Field[Ent, St, @m.Staged]
}

///|
let ent_pen : @m.Pen[Ent] = @m.pen(@m.name("Ent"), c => {
  acc: c.refers("acc_id", acc.name),
  amount: c.col("amount", @m.int),
  after: c.col("after", @m.int),
  st: c.state("st", all=all_st, born=[P, H, D]),
})

///|
let ent : @m.Entity[Ent] = ent_pen.entity()

///|
struct Ask {
  acc : @m.Field[Ask, @m.Id[Acc], @m.Link]
  nth : @m.Field[Ask, Int64, @m.Fixed]
  by : @m.Field[Ask, Int64, @m.Fixed]
}

///|
let ask_pen : @m.Pen[Ask] = @m.pen(@m.name("Ask"), c => {
  acc: c.refers("acc_id", acc.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
let ask : @m.Entity[Ask] = ask_pen.entity()

///|
struct Asking {
  acc : @m.Field[Asking, @m.Id[Acc], @m.Told]
  by : @m.Field[Asking, Array[Int64], @m.Told]
  asks : @m.Appends[Asking, Ask]
}

///|
let asking : @m.Interaction[Asking, Unit, @m.System] = @m.interaction(
  "Asking",
  who=@m.system,
  outcome=@m.done(),
  i => {
    acc: i.arg_id("acc_id", acc.name, @m.anyones()),
    by: i.arg("by", @m.list(@m.int)),
    asks: i.appends(ask),
  },
  decide=(_, args, i) => {
    let all = args[i.by]
    Array::makei(all.length(), n => {
      ask_pen.row(i.asks, [
        ask.f.acc.to(args[i.acc]),
        ask.f.nth.to(n.to_int64()),
        ask.f.by.to(all[n]),
      ])
    })
  },
)

///|
struct Pick {
  ent : @m.Field[Pick, @m.Id[Ent], @m.Link]
}

///|
let pick_pen : @m.Pen[Pick] = @m.pen(@m.name("Pick"), c => {
  ent: c.refers("ent_id", ent.name),
})

///|
let pick : @m.Entity[Pick] = pick_pen.entity()

///|
struct Picking {
  a : @m.Field[Picking, @m.Id[Ent], @m.Told]
  b : @m.Field[Picking, @m.Id[Ent], @m.Told]
  picks : @m.Appends[Picking, Pick]
}

///|
let picking : @m.Interaction[Picking, Unit, @m.System] = @m.interaction(
  "Picking",
  who=@m.system,
  outcome=@m.done(),
  i => {
    a: i.arg_id("a_id", ent.name, @m.anyones()),
    b: i.arg_id(
      "b_id",
      ent.name,
      @m.anyones().on_its_own(why="for this example"),
    ),
    picks: i.appends(pick),
  },
  decide=(_, args, i) => {
    [
      pick_pen.row(i.picks, [pick.f.ent.to(args[i.a])]),
      pick_pen.row(i.picks, [pick.f.ent.to(args[i.b])]),
    ]
  },
)

///|
type OnAsk = @m.Step[Ask]

///|
fn on_acc(
  cases : (@m.Host[Acc, Ask], @m.Event[Acc, Ask]) -> @m.Cases[Acc, Ask],
) -> OnAsk {
  @m.at(acc, e => @m.by_id(e[ask.f.acc]), cases)
}

///|
/// `ordered`: one after the other, as they stand in the list that was asked for.
fn by_nth(
  cases : (@m.Host[Acc, Ask], @m.Event[Acc, Ask]) -> @m.Cases[Acc, Ask],
  ordered : Bool,
) -> OnAsk {
  on_acc((x, e) => {
    if ordered {
      acc_pen.in_turn(by=[e[ask.f.nth].first_least()], cases(x, e))
    } else {
      cases(x, e)
    }
  })
}

///|
fn placed(
  cases : (@m.Host[Acc, Ask], @m.Event[Acc, Ask]) -> @m.Cases[Acc, Ask],
  place : Int32,
  ordered : Bool,
) -> OnAsk {
  on_acc((x, e) => {
    in_its_turn(acc_pen, if ordered { Some(place) } else { None }, cases(x, e))
  })
}

///|
/// One entry.
fn entry(
  x : @m.Host[Acc, Ask],
  amount : @m.Expr[Acc, Ask, Int64],
  after : @m.Expr[Acc, Ask, Int64],
  st : St,
) -> @m.Then[Acc, Ask] {
  ent_pen.births(_ => {
    [
      ent.f.acc.from(x.id()),
      ent.f.amount.from(amount),
      ent.f.after.from(after),
      ent.f.st.born(st),
    ]
  })
}

///|
fn acc_module(
  steps : Array[OnAsk],
  more~ : (@m.Wiring) -> Unit = _ => (),
) -> @m.Module {
  @m.module_(
    "acc",
    [
      acc.part(),
      ent.part(),
      ask.part(),
      asking.part(),
      pick.part(),
      picking.part(),
    ],
    wires=w => {
      w.compute(
        acc.f.held,
        @m.count(ent, by=ent.f.acc, where_=x => x[ent.f.st].among([H])),
      )
      w.compute(
        acc.f.bal,
        @m.sum(ent, by=ent.f.acc, value=x => x[ent.f.amount]),
      )
      w.on(ask.born(), steps)
      more(w)
    },
  )
}

///|
async fn asks(
  name : String,
  expect : String,
  steps : Array[OnAsk],
  by : Array[Int64],
  cap~ : Int64 = 0L,
  has~ : Int64 = 0L,
  cols~ : String = "\"amount\", \"after\", \"st\"",
) -> Unit {
  came(name, expect, acc_module(steps), [("Ent", cols)], async fn(t) {
    let id = t.seed(acc, [
      @trial.holds(acc.f.cap, cap),
      @trial.holds(acc.f.st, P),
    ])
    if has != 0L {
      ignore(
        t.seed(ent, [
          @trial.holds(ent.f.acc, id),
          @trial.holds(ent.f.amount, has),
          @trial.holds(ent.f.after, 0L),
          @trial.holds(ent.f.st, P),
        ]),
      )
    }
    ignore(
      t
      .app()
      .dispatch(asking, by=t.door().system("c"), [
        asking.f.acc.to(id),
        asking.f.by.to(by),
      ]),
    )
  })
}

///|
async test "one account" {
  let zero : @m.Expr[Acc, Ask, Int64] = @m.lit(0L)
  let seat = o => {
    by_nth(
      (x, e) => {
        @m.when(
          x[acc.f.held].less(x[acc.f.cap]),
          entry(x, e[ask.f.nth], @m.lit(0L), H),
        ).otherwise(entry(x, e[ask.f.nth], @m.lit(0L), D))
      },
      o,
    )
  }
  asks(
    "one seat, two at once, no order",
    "needs an order",
    [seat(false)],
    [0L, 0L],
    cap=1L,
  )
  asks(
    "one seat, two at once, as in the payload",
    "0 0 h, 1 0 d",
    [seat(true)],
    [0L, 0L],
    cap=1L,
  )
  let share = o => {
    by_nth(
      (x, e) => {
        let left = x[acc.f.cap] - x[acc.f.bal]
        @m.when(
          left.more(@m.lit(0L)),
          entry(
            x,
            @m.choose(e[ask.f.by].less(left), e[ask.f.by], left),
            e[ask.f.nth],
            P,
          ),
        ).otherwise(@m.skip(why="nothing left"))
      },
      o,
    )
  }
  asks(
    "a hundred to give out and three that ask for sixty, no order",
    "needs an order",
    [share(false)],
    [60L, 60L, 60L],
    cap=100L,
  )
  asks(
    "a hundred to give out and three that ask for sixty, in order",
    "0 60 p, 1 40 p",
    [share(true)],
    [60L, 60L, 60L],
    cap=100L,
    cols="\"after\", \"amount\", \"st\"",
  )
  let into = (o, after) => {
    by_nth(
      (x, e) => {
        @m.always(
          entry(
            x,
            e[ask.f.by],
            if after {
              x[acc.f.bal] + e[ask.f.by]
            } else {
              zero
            },
            P,
          ),
        )
      },
      o,
    )
  }
  asks(
    "entries with the balance after them, no order",
    "needs an order",
    [into(false, true)],
    [30L, 50L],
    has=100L,
  )
  asks(
    "entries with the balance after them, in order",
    "30 130 p, 50 180 p, 100 0 p",
    [into(true, true)],
    [30L, 50L],
    has=100L,
  )
  asks(
    "entries that only add, no order",
    "30 0 p, 50 0 p, 100 0 p",
    [into(false, false)],
    [30L, 50L],
    has=100L,
  )
  let two = n => {
    on_acc((x, _) => @m.always(entry(x, @m.lit(n), x[acc.f.bal] + @m.lit(n), P)))
  }
  asks(
    "two rules that both read the balance and both move it",
    "needs an order",
    [two(30L), two(-10L)],
    [0L],
  )
  let put = o => {
    placed(
      (x, e) => {
        @m.when(
          e[ask.f.by].more(@m.lit(0L)),
          entry(x, e[ask.f.by], @m.lit(0L), P),
        ).otherwise(@m.skip(why="not in"))
      },
      0,
      o,
    )
  }
  let take = o => {
    placed(
      (x, e) => {
        @m.when(
          e[ask.f.by].less(@m.lit(0L)) & x[acc.f.bal].at_least(@m.lit(120L)),
          entry(x, e[ask.f.by], @m.lit(0L), P),
        ).otherwise(@m.skip(why="not enough"))
      },
      1,
      o,
    )
  }
  asks(
    "entries: put, then take what is there, no order",
    "needs an order",
    [put(false), take(false)],
    [50L, -120L],
    has=100L,
  )
  asks(
    "entries: put, then take what is there, in order",
    "-120 0 p, 50 0 p, 100 0 p",
    [put(true), take(true)],
    [50L, -120L],
    has=100L,
  )
  // Each rule here has two causes. That they are on their own rows, or do what the other has done, is not told by the columns.
  let full = (place : Int32?) => {
    acc_module([], more=w => {
      w.on(pick.born(), [
        @m.at(ent, e => @m.by_id(e[pick.f.ent]), (x, _) => {
          in_its_turn(
            ent_pen,
            place,
            @m.always(
              ent_pen.apply(x.moves(ent.f.st, from=[P], to=H, or_refuse=no)),
            ),
          )
        }),
      ])
      w.on(ent.f.st.enters(H), [
        @m.at(acc, e => @m.by_id(e[ent.f.acc]), (a, _) => {
          in_its_turn(
            acc_pen,
            place,
            @m.when(
              a[acc.f.held].at_least(@m.lit(2L)),
              acc_pen.apply(a.moves(acc.f.st, from=[P], to=H, or_refuse=no)),
            ).otherwise(@m.skip(why="some left")),
          )
        }),
      ])
      w.on(acc.f.st.enters(H), [
        @m.each(
          ent,
          within=ent.f.acc,
          of=e => e.id(),
          where_=(x, _) => x[ent.f.st].among([P]),
          through=@m.any_order(why="each on its own"),
          door=@m.still_open(why="for this example"),
          (x, _) => {
            in_its_turn(
              ent_pen,
              place,
              @m.always(
                ent_pen.apply(x.moves(ent.f.st, from=[P], to=D, or_refuse=no)),
              ),
            )
          },
        ),
      ])
    })
  }
  for place in [Some(0), None] {
    let (name, expect, asks) = match place {
      Some(_) =>
        (
          "full: it ends once, and the others are told", "h 1 | 1 h, 2 h, 3 d", "",
        )
      None =>
        (
          "full, nothing said", "needs an order", "acc: Pick born#1 ; itself, for two causes: Ent.st | acc: Ent.st enters h#1 ; itself, for two causes: Acc.st | acc: Acc.st enters h#1 ; itself, for two causes: Ent.st",
        )
    }
    came(
      name,
      expect,
      full(place),
      [("Acc", "\"st\", 1"), ("Ent", "\"amount\", \"st\"")],
      asks~,
      async fn(t) {
        let id = t.seed(acc, [
          @trial.holds(acc.f.cap, 2L),
          @trial.holds(acc.f.st, P),
        ])
        let e = []
        for n in [1L, 2L, 3L] {
          e.push(
            t.seed(ent, [
              @trial.holds(ent.f.acc, id),
              @trial.holds(ent.f.amount, n),
              @trial.holds(ent.f.after, 0L),
              @trial.holds(ent.f.st, P),
            ]),
          )
        }
        ignore(
          t
          .app()
          .dispatch(picking, by=t.door().system("c"), [
            picking.f.a.to(e[0]),
            picking.f.b.to(e[1]),
          ]),
        )
      },
    )
  }
}

///|
struct Trip {
  st : @m.Field[Trip, St, @m.Staged]
  why : @m.Field[Trip, Int64, @m.Mutable]
}

///|
let trip_pen : @m.Pen[Trip] = @m.pen(@m.name("Trip"), c => {
  st: c.state("st", all=all_st, born=[P, D]),
  why: c.mutable("why", @m.int),
})

///|
let trip : @m.Entity[Trip] = trip_pen.entity()

///|
struct Right {
  trip : @m.Field[Right, @m.Id[Trip], @m.Link]
  st : @m.Field[Right, St, @m.Staged]
}

///|
let right__pen : @m.Pen[Right] = @m.pen(@m.name("Right"), c => {
  trip: c.refers("trip_id", trip.name),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let right_ : @m.Entity[Right] = right__pen.entity()

///|
struct Left {
  trip : @m.Field[Left, @m.Id[Trip], @m.Link]
  other : @m.Field[Left, @m.Id[Right], @m.Link]
  st : @m.Field[Left, St, @m.Staged]
}

///|
let left__pen : @m.Pen[Left] = @m.pen(@m.name("Left"), c => {
  trip: c.refers("trip_id", trip.name),
  other: c.refers("other_id", right_.name),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let left_ : @m.Entity[Left] = left__pen.entity()

///|
struct Ban {
  l : @m.Field[Ban, @m.Id[Left], @m.Told]
  r : @m.Field[Ban, @m.Id[Right], @m.Told]
  o : @m.Field[Ban, @m.Id[Trip], @m.Told]
}

///|
let ban : @m.Interaction[Ban, Unit, @m.System] = @m.interaction(
  "Ban",
  who=@m.system,
  outcome=@m.done(),
  i => {
    l: i.arg_id("l_id", left_.name, @m.anyones()),
    r: i.arg_id(
      "r_id",
      right_.name,
      @m.anyones().on_its_own(why="for this example"),
    ),
    o: i.arg_id(
      "o_id",
      trip.name,
      @m.anyones().on_its_own(why="for this example"),
    ),
  },
)

///|
/// The trip is called off, and why. `strict`: whatever state it is in, so that the move itself refuses.
fn[V] call_off(
  the_trip : (@m.Event[Trip, V]) -> @m.Expr[Trip, V, @m.Id[Trip]],
  why : Int64,
  place : Int32?,
  strict~ : Bool,
) -> @m.Step[V] {
  @m.at(trip, e => @m.by_id(the_trip(e)), (x, _) => {
    let go = trip_pen.apply(x.moves(trip.f.st, from=[P], to=D, or_refuse=no), more=[
      x.set(trip.f.why, @m.lit(why)),
    ])
    in_its_turn(
      trip_pen,
      place,
      if strict {
        @m.always(go)
      } else {
        @m.when(x[trip.f.st].among([P]), go).otherwise(@m.skip(why="over"))
      },
    )
  })
}

///|
async fn banned(
  name : String,
  expect : String,
  begins : St,
  wires : (@m.Wiring) -> Unit,
  asks~ : String = "",
) -> Unit {
  let m = @m.module_(
    "ban",
    [trip.part(), left_.part(), right_.part(), ban.part()],
    wires~,
  )
  came(name, expect, m, [("Trip", "\"st\", \"why\"")], asks~, async fn(t) {
    let o = t.seed(trip, [
      @trial.holds(trip.f.st, begins),
      @trial.holds(trip.f.why, 0L),
    ])
    let r = t.seed(right_, [
      @trial.holds(right_.f.trip, o),
      @trial.holds(right_.f.st, P),
    ])
    let l = t.seed(left_, [
      @trial.holds(left_.f.trip, o),
      @trial.holds(left_.f.other, r),
      @trial.holds(left_.f.st, P),
    ])
    ignore(
      t
      .app()
      .dispatch(ban, by=t.door().system("c"), [
        ban.f.l.to(l),
        ban.f.r.to(r),
        ban.f.o.to(o),
      ]),
    )
  })
}

///|
async test "one trip called off from several sides" {
  let l_off : (Ban) -> @m.Step[Ban] = i => {
    @m.at(left_, e => @m.by_id(e[i.l]), (x, _) => {
      @m.always(
        left__pen.apply(x.moves(left_.f.st, from=[P], to=H, or_refuse=no)),
      )
    })
  }
  let r_off : (Ban) -> @m.Step[Ban] = i => {
    @m.at(right_, e => @m.by_id(e[i.r]), (x, _) => {
      @m.always(
        right__pen.apply(x.moves(right_.f.st, from=[P], to=H, or_refuse=no)),
      )
    })
  }
  let even = o => {
    (w : @m.Wiring) => {
      w.when_asked(ban, (i, _) => [l_off(i), r_off(i)])
      w.on(left_.f.st.enters(H), [
        call_off(
          e => e[left_.f.trip],
          1L,
          if o {
            Some(0)
          } else {
            None
          },
          strict=false,
        ),
      ])
      w.on(right_.f.st.enters(H), [
        call_off(
          e => e[right_.f.trip],
          2L,
          if o {
            Some(1)
          } else {
            None
          },
          strict=false,
        ),
      ])
    }
  }
  banned(
    "two sides of the same depth, no order",
    "needs an order",
    P,
    even(false),
    asks="ban: Left.st enters h#1 ; ban: Right.st enters h#1: Trip.st, Trip.why",
  )
  banned(
    "two sides of the same depth, it is said which is first",
    "d 1",
    P,
    even(true),
  )
  let uneven = (w : @m.Wiring) => {
    w.when_asked(ban, (i, _) => {
      [l_off(i), call_off(e => e[i.o], 1L, None, strict=true)]
    })
    w.on(left_.f.st.enters(H), [
      call_off(e => e[left_.f.trip], 2L, None, strict=true),
    ])
  }
  banned("two sides of another depth", "d 1", P, uneven)
  banned("a trip called off long ago", "refused", D, uneven)
  banned("called off, put away, and called off once more", "refused", P, w => {
    w.when_asked(ban, (i, _) => {
      [l_off(i), call_off(e => e[i.o], 1L, None, strict=true)]
    })
    w.on(trip.f.st.enters(D), [
      @m.at(trip, _ => @m.own_row(), (x, _) => {
        @m.always(
          trip_pen.apply(x.moves(trip.f.st, from=[D], to=Z, or_refuse=no)),
        )
      }),
    ])
    // The other side is only off a layer later.
    w.on(left_.f.st.enters(H), [
      @m.at(right_, e => @m.by_id(e[left_.f.other]), (x, _) => {
        @m.always(
          right__pen.apply(x.moves(right_.f.st, from=[P], to=H, or_refuse=no)),
        )
      }),
    ])
    w.on(right_.f.st.enters(H), [
      call_off(e => e[right_.f.trip], 2L, None, strict=true),
    ])
  })
}

///|
struct Person {
  st : @m.Field[Person, St, @m.Staged]
}

///|
let person_pen : @m.Pen[Person] = @m.pen(@m.name("Person"), c => {
  st: c.state("st", all=all_st, born=[P]),
})

///|
let person : @m.Entity[Person] = person_pen.entity()

///|
struct Pair {
  first : @m.Field[Pair, @m.Id[Person], @m.Link]
  second : @m.Field[Pair, @m.Id[Person], @m.Link]
  nth : @m.Field[Pair, Int64, @m.Fixed]
  st : @m.Field[Pair, St, @m.Staged]
  why : @m.Field[Pair, Int64, @m.Mutable]
}

///|
let pair_pen : @m.Pen[Pair] = @m.pen(@m.name("Pair"), c => {
  first: c.refers("first_id", person.name),
  second: c.refers("second_id", person.name),
  nth: c.col("nth", @m.int),
  st: c.state("st", all=all_st, born=[P]),
  why: c.mutable("why", @m.int),
})

///|
let pair : @m.Entity[Pair] = pair_pen.entity()

///|
struct Leave {
  u : @m.Field[Leave, @m.Id[Person], @m.Told]
}

///|
let leave : @m.Interaction[Leave, Unit, @m.System] = @m.interaction(
  "Leave",
  who=@m.system,
  outcome=@m.done(),
  i => { u: i.arg_id("u_id", person.name, @m.anyones()), },
)

///|
async test "somebody leaves who is the first of some pairs and the second of others" {
  let side = (
    which : @m.Field[Pair, @m.Id[Person], @m.Link],
    why,
    place,
    ordered,
  ) => {
    @m.each(
      pair,
      within=which,
      of=e => e.id(),
      where_=(x, _) => x[pair.f.st].among([P]),
      through=@m.any_order(why="each on its own"),
      door=@m.still_open(why="for this example"),
      (x, _) => {
        in_its_turn(
          pair_pen,
          if ordered {
            Some(place)
          } else {
            None
          },
          @m.when(
            x[pair.f.st].among([P]),
            pair_pen.apply(x.moves(pair.f.st, from=[P], to=D, or_refuse=no), more=[
              x.set(pair.f.why, @m.lit(why)),
            ]),
          ).otherwise(@m.skip(why="over")),
        )
      },
    )
  }
  let left = async fn(
    name : String,
    expect : String,
    ordered : Bool,
    both : Bool,
    asks : String,
  ) {
    let m = @m.module_("leave", [person.part(), pair.part(), leave.part()], wires=w => {
      w.when_asked(leave, (i, _) => {
        [
          @m.at(person, e => @m.by_id(e[i.u]), (x, _) => {
            @m.always(
              person_pen.apply(
                x.moves(person.f.st, from=[P], to=H, or_refuse=no),
              ),
            )
          }),
        ]
      })
      w.on(person.f.st.enters(H), [
        side(pair.f.first, 1L, 0, ordered),
        side(pair.f.second, 2L, 1, ordered),
      ])
    })
    came(name, expect, m, [("Pair", "\"nth\", \"why\", \"st\"")], asks~, async fn(
      t,
    ) {
      let u = []
      for _ in 0..<3 {
        u.push(t.seed(person, [@trial.holds(person.f.st, P)]))
      }
      let paired = async fn(n : Int64, b : Int32, s : Int32) {
        ignore(
          t.seed(pair, [
            @trial.holds(pair.f.first, u[b]),
            @trial.holds(pair.f.second, u[s]),
            @trial.holds(pair.f.nth, n),
            @trial.holds(pair.f.st, P),
            @trial.holds(pair.f.why, 0L),
          ]),
        )
      }
      paired(1L, 0, 1)
      paired(2L, 2, 0)
      if both {
        paired(3L, 0, 0)
      }
      ignore(
        t.app().dispatch(leave, by=t.door().system("c"), [leave.f.u.to(u[0])]),
      )
    })
  }
  let meet = "leave: Person.st enters h#1 ; leave: Person.st enters h#2: Pair.st, Pair.why"
  left(
    "somebody leaves who is never both of one pair, no order", "needs an order",
    false, false, meet,
  )
  left(
    "somebody leaves who is never both of one pair", "1 1 d, 2 2 d", true, false,
    "",
  )
  left(
    "somebody leaves who is both of one pair, no order", "needs an order", false,
    true, meet,
  )
  left(
    "somebody leaves who is both of one pair, the first says why", "1 1 d, 2 2 d, 3 1 d",
    true, true, "",
  )
}

///|
struct Note {
  hand : @m.Field[Note, Bool, @m.Mutable]
  was : @m.Field[Note, St, @m.Mutable]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  hand: c.mutable("hand", @m.bool),
  was: c.mutable("was", @m.one_of(all_st)),
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
struct Paper {
  st : @m.Field[Paper, St, @m.Staged]
}

///|
let paper_pen : @m.Pen[Paper] = @m.pen(@m.name("Paper"), c => {
  st: c.state("st", all=all_st, born=[P]),
})

///|
let paper : @m.Entity[Paper] = paper_pen.entity()

///|
struct Again {
  note : @m.Field[Again, @m.Id[Note], @m.Link]
  paper : @m.Field[Again, @m.Id[Paper], @m.Link]
}

///|
let again_pen : @m.Pen[Again] = @m.pen(@m.name("Again"), c => {
  note: c.refers("note_id", note.name),
  paper: c.refers("paper_id", paper.name),
})

///|
let again : @m.Entity[Again] = again_pen.entity()

///|
struct TryAgain {
  note : @m.Field[TryAgain, @m.Id[Note], @m.Told]
  paper : @m.Field[TryAgain, @m.Id[Paper], @m.Told]
  agains : @m.Appends[TryAgain, Again]
}

///|
let try_again : @m.Interaction[TryAgain, Unit, @m.System] = @m.interaction(
  "TryAgain",
  who=@m.system,
  outcome=@m.done(),
  i => {
    note: i.arg_id("note_id", note.name, @m.anyones()),
    paper: i.arg_id("paper_id", paper.name, @m.anyones()),
    agains: i.appends_one(again),
  },
  decide=(_, args, i) => {
    [
      again_pen.row(i.agains, [
        again.f.note.to(args[i.note]),
        again.f.paper.to(args[i.paper]),
      ]),
    ]
  },
)

///|
/// They meet in what both of them write, and each pen has a say in its own.
fn[H] of_both(place : Int32?, cases : @m.Cases[H, Again]) -> @m.Cases[H, Again] {
  in_its_turn(paper_pen, place, in_its_turn(note_pen, place, cases))
}

///|
async test "each reads what the other writes" {
  // By the paper, which is first here, the hand is asked before it is taken away; by the other way it is too late for that.
  let both = "again: Again born#1 ; again: Again born#2: Paper.st, Note.hand"
  for
    case in [
      ("nothing said", None, None, "needs an order", both),
      ("the paper first", Some(0), Some(1), "h 1 | h 1", ""),
      ("the note first", Some(1), Some(0), "p 1 | p 1", ""),
    ] {
    let (name, of_paper, of_note, expect, asks) = case
    let m = @m.module_(
      "again",
      [note.part(), paper.part(), again.part(), try_again.part()],
      wires=w => {
        w.on(again.born(), [
          @m.at(paper, e => @m.by_id(e[again.f.paper]), (x, e) => {
            of_both(
              of_paper,
              @m.when(
                e[again.f.note.then(note.f.hand)],
                paper_pen.apply(
                  x.moves(paper.f.st, from=[P], to=H, or_refuse=no),
                ),
              ).otherwise(@m.skip(why="by itself")),
            )
          }),
          @m.at(note, e => @m.by_id(e[again.f.note]), (x, e) => {
            of_both(
              of_note,
              @m.always(
                note_pen.apply(x.set(note.f.hand, @m.lit(false)), more=[
                  x.set(note.f.was, e[again.f.paper.then(paper.f.st)]),
                ]),
              ),
            )
          }),
        ])
      },
    )
    came(
      "each reads what the other writes, and writes its own: \{name}",
      expect,
      m,
      [("Note", "\"was\", 1"), ("Paper", "\"st\", 1")],
      asks~,
      async fn(t) {
        let n = t.seed(note, [
          @trial.holds(note.f.hand, true),
          @trial.holds(note.f.was, Z),
        ])
        let p = t.seed(paper, [@trial.holds(paper.f.st, P)])
        ignore(
          t
          .app()
          .dispatch(try_again, by=t.door().system("c"), [
            try_again.f.note.to(n),
            try_again.f.paper.to(p),
          ]),
        )
      },
    )
  }
}

///|
/// A trunk with three branches, a twig on each and a leaf on every twig.
struct Trunk {
  taken : @m.Field[Trunk, Int64, @m.Derived]
  st : @m.Field[Trunk, St, @m.Staged]
}

///|
let trunk_pen : @m.Pen[Trunk] = @m.pen(@m.name("Trunk"), c => {
  taken: c.derived("taken", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let trunk : @m.Entity[Trunk] = trunk_pen.entity()

///|
struct Branch {
  trunk : @m.Field[Branch, @m.Id[Trunk], @m.Link]
  nth : @m.Field[Branch, Int64, @m.Fixed]
  st : @m.Field[Branch, St, @m.Staged]
}

///|
let branch_pen : @m.Pen[Branch] = @m.pen(@m.name("Branch"), c => {
  trunk: c.refers("trunk_id", trunk.name),
  nth: c.col("nth", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let branch : @m.Entity[Branch] = branch_pen.entity()

///|
struct Twig {
  branch : @m.Field[Twig, @m.Id[Branch], @m.Link]
  nth : @m.Field[Twig, Int64, @m.Fixed]
  st : @m.Field[Twig, St, @m.Staged]
}

///|
let twig_pen : @m.Pen[Twig] = @m.pen(@m.name("Twig"), c => {
  branch: c.refers("branch_id", branch.name),
  nth: c.col("nth", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let twig : @m.Entity[Twig] = twig_pen.entity()

///|
struct Leaf {
  twig : @m.Field[Leaf, @m.Id[Twig], @m.Link]
  nth : @m.Field[Leaf, Int64, @m.Fixed]
  st : @m.Field[Leaf, St, @m.Staged]
}

///|
let leaf_pen : @m.Pen[Leaf] = @m.pen(@m.name("Leaf"), c => {
  twig: c.refers("twig_id", twig.name),
  nth: c.col("nth", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let leaf : @m.Entity[Leaf] = leaf_pen.entity()

///|
struct Pluck {
  p : @m.Field[Pluck, @m.Id[Leaf], @m.Told]
}

///|
let pluck : @m.Interaction[Pluck, Unit, @m.System] = @m.interaction(
  "Pluck",
  who=@m.system,
  outcome=@m.done(),
  i => { p: i.arg_id("p_id", leaf.name, @m.anyones()), },
)

///|
async test "what one leaf sets off ends seven layers later" {
  // Two branches are dropped at once, and each drops what is on it. That this is not the same is not told by the columns.
  for place in [Some(0), None] {
    let m = @m.module_(
      "cascade",
      [trunk.part(), branch.part(), twig.part(), leaf.part(), pluck.part()],
      wires=w => {
        w.compute(
          trunk.f.taken,
          @m.count(branch, by=branch.f.trunk, where_=x => {
            x[branch.f.st].among([H])
          }),
        )
        w.when_asked(pluck, (i, _) => {
          [
            @m.at(leaf, e => @m.by_id(e[i.p]), (x, _) => {
              @m.always(
                leaf_pen.apply(x.moves(leaf.f.st, from=[P], to=H, or_refuse=no)),
              )
            }),
          ]
        })
        w.on(leaf.f.st.enters(H), [
          @m.at(twig, e => @m.by_id(e[leaf.f.twig]), (x, _) => {
            @m.always(
              twig_pen.apply(x.moves(twig.f.st, from=[P], to=H, or_refuse=no)),
            )
          }),
        ])
        w.on(twig.f.st.enters(H), [
          @m.at(branch, e => @m.by_id(e[twig.f.branch]), (x, _) => {
            @m.always(
              branch_pen.apply(
                x.moves(branch.f.st, from=[P], to=H, or_refuse=no),
              ),
            )
          }),
        ])
        w.on(branch.f.st.enters(H), [
          @m.at(trunk, e => @m.by_id(e[branch.f.trunk]), (x, _) => {
            @m.when(
              x[trunk.f.taken].at_least(@m.lit(1L)),
              trunk_pen.apply(x.moves(trunk.f.st, from=[P], to=H, or_refuse=no)),
            ).otherwise(@m.skip(why="not full"))
          }),
        ])
        w.on(trunk.f.st.enters(H), [
          @m.each(
            branch,
            within=branch.f.trunk,
            of=e => e.id(),
            where_=(x, _) => x[branch.f.st].among([P]),
            through=@m.any_order(why="each on its own"),
            door=@m.still_open(why="for this example"),
            (x, _) => {
              @m.always(
                branch_pen.apply(
                  x.moves(branch.f.st, from=[P], to=D, or_refuse=no),
                ),
              )
            },
          ),
        ])
        w.on(branch.f.st.enters(D), [
          @m.each(
            twig,
            within=twig.f.branch,
            of=e => e.id(),
            where_=(x, _) => x[twig.f.st].among([P]),
            through=@m.any_order(why="each on its own"),
            door=@m.still_open(why="for this example"),
            (x, _) => {
              in_its_turn(
                twig_pen,
                place,
                @m.always(
                  twig_pen.apply(
                    x.moves(twig.f.st, from=[P], to=D, or_refuse=no),
                  ),
                ),
              )
            },
          ),
        ])
        w.on(twig.f.st.enters(D), [
          @m.each(
            leaf,
            within=leaf.f.twig,
            of=e => e.id(),
            where_=(x, _) => x[leaf.f.st].among([P]),
            through=@m.any_order(why="each on its own"),
            door=@m.still_open(why="for this example"),
            (x, _) => {
              in_its_turn(
                leaf_pen,
                place,
                @m.always(
                  leaf_pen.apply(
                    x.moves(leaf.f.st, from=[P], to=D, or_refuse=no),
                  ),
                ),
              )
            },
          ),
        ])
      },
    )
    let cols = "\"nth\", \"st\""
    came(
      if place is None {
        "up from one leaf to the trunk, and down, nothing said"
      } else {
        "up from one leaf to the trunk, and down to the leaves of the others"
      },
      if place is None {
        "needs an order"
      } else {
        "1 h, 2 d, 3 d | 1 h, 2 d, 3 d | 1 h, 2 d, 3 d | h 1"
      },
      m,
      [
        ("Leaf", cols),
        ("Twig", cols),
        ("Branch", cols),
        ("Trunk", "\"st\", \"taken\""),
      ],
      asks=if place is None {
        "cascade: Branch.st enters d#1 ; itself, for two causes: Twig.st | cascade: Twig.st enters d#1 ; itself, for two causes: Leaf.st"
      } else {
        ""
      },
      async fn(t) {
        let d = t.seed(trunk, [@trial.holds(trunk.f.st, P)])
        let ps = []
        for n in [1L, 2L, 3L] {
          let a = t.seed(branch, [
            @trial.holds(branch.f.trunk, d),
            @trial.holds(branch.f.nth, n),
            @trial.holds(branch.f.st, P),
          ])
          let o = t.seed(twig, [
            @trial.holds(twig.f.branch, a),
            @trial.holds(twig.f.nth, n),
            @trial.holds(twig.f.st, P),
          ])
          ps.push(
            t.seed(leaf, [
              @trial.holds(leaf.f.twig, o),
              @trial.holds(leaf.f.nth, n),
              @trial.holds(leaf.f.st, P),
            ]),
          )
        }
        ignore(
          t
          .app()
          .dispatch(pluck, by=t.door().system("c"), [pluck.f.p.to(ps[0])]),
        )
      },
    )
  }
}
