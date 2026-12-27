// Which rows a rule may come to is told before anything is done, and they are held by then: also those
// it only comes to by what another has done before it, whatever has caused the two, and those of which
// it cannot be told which of several it will be. `came` refuses a row that is held late.

///|
/// Somebody asks something of a hall, of two of its stools, or of either.
struct Ask_ {
  hall : @m.Field[Ask_, @m.Id[Hall], @m.Found]
  one : @m.Field[Ask_, @m.Id[Stool], @m.Found]
  two : @m.Field[Ask_, @m.Id[Stool], @m.Found]
}

///|
fn[U] ask_(who : @m.Who[U]) -> @m.Interaction[Ask_, Unit, U] {
  @m.interaction("Ask", who~, outcome=@m.done(), i => {
    hall: i.arg_row(
      "hall_id",
      hall.name,
      missing=no,
      on_its_own="for this example",
    ),
    one: i.arg_row(
      "one_id",
      stool.name,
      missing=no,
      on_its_own="for this example",
    ),
    two: i.arg_row(
      "two_id",
      stool.name,
      missing=no,
      on_its_own="for this example",
    ),
  })
}

///|
let asks_of : @m.Interaction[Ask_, Unit, @m.System] = ask_(@m.system)

///|
/// `stools`: k, n, m and state of each; the first and the last of them are the two that are named.
/// What is there afterwards: the same of each stool, and of the hall the number it has.
async fn asked(
  name : String,
  expect : String,
  stools : Array[(Int64, Int64, Int64, St)],
  rules : (Ask_) -> Array[@m.Step[Ask_]],
  most~ : Int64 = 0L,
  counted~ : Array[St] = [P, H],
  wires~ : (@m.Wiring) -> Unit = _ => (),
  asks~ : String = "",
) -> Unit {
  let m = stools_module([], counted~, more=[asks_of.part()], wires=w => {
    w.when_asked(asks_of, (i, _) => rules(i))
    wires(w)
  })
  came(name, expect, m, stool_tables, asks~, async fn(t) {
    let (id, all) = seated(t, most, stools)
    ignore(
      t
      .app()
      .dispatch(asks_of, by=t.door().system("c"), [
        asks_of.f.hall.to(id),
        asks_of.f.one.to(all[0]),
        asks_of.f.two.to(all[all.length() - 1]),
      ]),
    )
  })
}

///|
let stool_tables : Array[(String, String)] = [
  ("Stool", "\"k\", \"n\", \"m\", \"st\""),
  ("Hall", "\"most\", 0"),
]

///|
async fn seated(
  t : @trial.Trial,
  most : Int64,
  stools : Array[(Int64, Int64, Int64, St)],
) -> (@m.Id[Hall], Array[@m.Id[Stool]]) {
  let id = t.seed(hall, [@trial.holds(hall.f.most, most)])
  let all = []
  for s in stools {
    all.push(
      t.seed(stool, [
        @trial.holds(stool.f.hall, id),
        @trial.holds(stool.f.k, s.0),
        @trial.holds(stool.f.n, s.1),
        @trial.holds(stool.f.m, s.2),
        @trial.holds(stool.f.st, s.3),
      ]),
    )
  }
  (id, all)
}

///|
/// The hall is given this number.
fn most_is(i : Ask_, n : Int64, place : Int32?) -> @m.Step[Ask_] {
  @m.at(hall, e => @m.by_id(e[i.hall]), (x, _) => {
    in_its_turn(
      hall_pen,
      place,
      @m.always(hall_pen.apply(x.set(hall.f.most, @m.lit(n)))),
    )
  })
}

///|
/// Each stool of the hall of which this holds is taken. `pen`: of what it meets the others in.
fn[E] takes_where(
  i : Ask_,
  pen : @m.Pen[E],
  where_ : (@m.Raw[Stool, Ask_], @m.Event[Stool, Ask_]) -> @m.Expr[
    Stool,
    Ask_,
    Bool,
  ],
  place : Int32?,
  through~ : @m.Through[Stool] = @m.any_order(why="each on its own"),
) -> @m.Step[Ask_] {
  let f = stool.f
  @m.each(stool, within=f.hall, of=e => e[i.hall], where_~, through~, (x, _) => {
    in_its_turn(
      pen,
      place,
      @m.always(stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no))),
    )
  })
}

///|
async test "which of a set are picked is told by what one before has changed elsewhere" {
  let f = stool.f
  let three = [(1L, 0L, 0L, P), (5L, 0L, 0L, P), (8L, 0L, 0L, P)]
  // Along a reference from what caused it.
  let below_most = (i : Ask_, place : Int32?) => {
    takes_where(
      i,
      hall_pen,
      (x, e) => x[f.k].less(e[i.hall.then(hall.f.most)]),
      place,
    )
  }
  asked(
    "the limit is raised, then all below it are taken",
    "1 0 0 h, 5 0 0 h, 8 0 0 p | 6 0",
    three,
    i => [most_is(i, 6L, Some(0)), below_most(i, Some(1))],
  )
  asked(
    "the limit is lowered, then all below it are taken",
    "1 0 0 h, 5 0 0 p, 8 0 0 p | 3 0",
    three,
    i => [most_is(i, 3L, Some(0)), below_most(i, Some(1))],
    most=9L,
  )
  asked(
    "the limit is raised, and nothing is said",
    "needs an order",
    three,
    i => [most_is(i, 6L, None), below_most(i, None)],
    asks="Ask#1 ; Ask#2: Hall.most",
  )
  // Then it goes by the limit as it was.
  asked(
    "all below the limit are taken, then it is raised",
    "1 0 0 p, 5 0 0 p, 8 0 0 p | 6 0",
    three,
    i => [most_is(i, 6L, Some(1)), below_most(i, Some(0))],
  )
  let number = (i : Ask_, k : Int64, n : Int64, place : Int32?) => {
    @m.at(
      stool,
      e => {
        @m.by_key(
          [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(k))],
          missing=@m.refuse(no),
        )
      },
      (x, _) => {
        in_its_turn(
          stool_pen,
          place,
          @m.always(stool_pen.apply(x.set(f.n, @m.lit(n)))),
        )
      },
    )
  }
  // Whether somebody counts, by what is asked of him and by what is asked of him only here.
  let open_hall = @m.callers("open_hall", of=hall, live=me => {
    [(me[hall.f.most].at_least(@m.lit(1L)), nobody_in)]
  })
  asked(
    "he comes to count, then all are taken because he does",
    "1 0 0 h, 5 0 0 h, 8 0 0 h | 1 0",
    three,
    i => {
      [
        most_is(i, 1L, Some(0)),
        takes_where(
          i,
          hall_pen,
          (_, e) => open_hall.is_live(e[i.hall]),
          Some(1),
        ),
      ]
    },
  )
  let with_a_sum = open_hall.only(
    "with_a_sum",
    me => me[hall.f.sum].at_least(@m.lit(6L)),
    or_refuse=nobody_in,
  )
  asked(
    "he comes to be one of those meant here, then all are taken because he is",
    "1 0 0 h, 5 0 0 h, 8 6 0 h | 1 0",
    three,
    i => {
      [
        number(i, 8L, 6L, Some(0)),
        takes_where(
          i,
          stool_pen,
          (_, e) => with_a_sum.is_live(e[i.hall]),
          Some(1),
          through=stool_pen.rows_in_turn(by=[f.k.rising()]),
        ),
      ]
    },
    most=1L,
  )
  for
    one in [
      (None, None, "needs an order"),
      (Some(0), Some(1), "1 0 0 p, 5 0 0 p, 8 6 0 p | 77 0"),
      // He is none of them yet.
      (Some(1), Some(0), "1 0 0 p, 5 0 0 p, 8 6 0 p | 1 0"),
    ] {
    asked(
      "he comes to be one of those, and the hall is told: \{@debug.to_string(one.0)}",
      one.2,
      three,
      i => {
        [
          number(i, 8L, 6L, one.0),
          @m.at(hall, e => @m.by_id(e[i.hall]), (x, e) => {
            in_its_turn(
              stool_pen,
              one.1,
              @m.when(
                with_a_sum.is_live(e[i.hall]),
                hall_pen.apply(x.set(hall.f.most, @m.lit(77L))),
              ).otherwise(@m.skip(why="he is none of them")),
            )
          }),
        ]
      },
      most=1L,
    )
  }
}

///|
async test "one before brings a row into the set" {
  let f = stool.f
  asked(
    "one is given nothing, then all with nothing are taken",
    "1 0 0 h, 5 0 0 h, 8 3 0 p | 0 0",
    [(1L, 4L, 0L, P), (5L, 0L, 0L, P), (8L, 3L, 0L, P)],
    i => {
      [
        @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
          stool_pen.in_turn(
            place=0,
            @m.always(stool_pen.apply(x.set(f.n, @m.lit(0L)))),
          )
        }),
        takes_where(i, stool_pen, (x, _) => x[f.n].less(@m.lit(1L)), Some(1)),
      ]
    },
  )
}

///|
/// A bell rings when it is time, or is rung by somebody outside. Whoever it is about counts while it
/// is on.
struct Bell {
  on : @m.Field[Bell, Bool, @m.Mutable]
  at : @m.Field[Bell, @m.Time, @m.Fixed]
  st : @m.Field[Bell, St, @m.Staged]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  on: c.mutable("on", @m.bool),
  at: c.col("at", @m.time),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let bell : @m.Entity[Bell] = bell_pen.entity()

///|
struct Ring_ {
  bell : @m.Field[Ring_, @m.Id[Bell], @m.Link]
  k : @m.Field[Ring_, Int64, @m.Fixed]
  st : @m.Field[Ring_, St, @m.Staged]
}

///|
let ring__pen : @m.Pen[Ring_] = @m.pen(@m.name("Ring"), c => {
  bell: c.refers("bell_id", bell.name),
  k: c.col("k", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let ring_ : @m.Entity[Ring_] = ring__pen.entity()

///|
let ringer : @m.Who[Bell] = @m.callers("ringer", of=bell, live=me => {
  [(me[bell.f.on], no)]
})

///|
/// The bell is done with, and is turned on.
fn[V] turned_on(x : @m.Host[Bell, V]) -> @m.Then[Bell, V] {
  let b = bell.f
  bell_pen.apply(x.moves(b.st, from=[P, H], to=D, or_refuse=no), more=[
    x.set(b.on, @m.lit(true)),
  ])
}

///|
/// Each ring of the bell is taken because that is on.
fn[V] takes_rings(
  of_ : (@m.Event[Ring_, V]) -> @m.Expr[Ring_, V, @m.Id[Bell]],
  place : Int32?,
) -> @m.Step[V] {
  let r = ring_.f
  @m.each(
    ring_,
    within=r.bell,
    of=of_,
    where_=(_, e) => ringer.is_live(of_(e)),
    through=@m.any_order(why="each on its own"),
    (x, _) => {
      in_its_turn(
        bell_pen,
        place,
        @m.always(ring__pen.apply(x.moves(r.st, from=[P], to=H, or_refuse=no))),
      )
    },
  )
}

///|
struct Heard {
  no : @m.Field[Heard, Int64, @m.Fixed]
}

///|
struct Pull {
  bell : @m.Field[Pull, @m.Id[Bell], @m.Told]
}

///|
async test "what has caused the two is an answer from outside, or that it is time" {
  let pull : @m.Interaction[Pull, Unit, @m.System] = @m.interaction(
    "Pull",
    who=@m.system,
    outcome=@m.done(),
    i => { bell: i.arg_id("bell_id", bell.name, @m.anyones()), },
  )
  let ask_outside : @m.Process[Bell, Heard] = bell_pen.process(
    "AskOutside",
    state=b => b.st,
    starts=[H],
    sends=b => [b[bell.f.at].sent("at")],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { no: c.col("no", @m.int), },
    completed=(_, x, _) => @m.always(turned_on(x)),
    failed=(x, _) => @m.always(turned_on(x)),
    unknown=Z,
    look_up=@m.never_look_up(why="for this example"),
    turned=@m.turned_only_recorded(why="for this example"),
  )
  let due = @m.timer("ItIsTime", of=bell, at=b => b.at, while_=b => {
    b[bell.f.st].among([P])
  })
  // An answer says only what becomes of the bell itself, and its rings go by what has become of it. That it is time causes
  // both rules at once, and then it is said which of them is first.
  let bells = (timed : Bool) => {
    let parts = [bell.part(), ring_.part(), pull.part()]
    @m.module_(
      "bells",
      [..parts, if timed { due.part() } else { ask_outside.part() }],
      wires=w => {
        if timed {
          w.on(due.due(), [
            @m.at(bell, _ => @m.own_row(), (x, _) => {
              bell_pen.in_turn(place=0, @m.always(turned_on(x)))
            }),
            takes_rings(e => e.row(), Some(1)),
          ])
        } else {
          w.on(bell.f.st.enters(D), [takes_rings(e => e.id(), None)])
        }
        w.when_asked(pull, (i, _) => {
          [
            @m.at(bell, e => @m.by_id(e[i.bell]), (x, _) => {
              @m.always(
                bell_pen.apply(x.moves(bell.f.st, from=[P], to=H, or_refuse=no)),
              )
            }),
          ]
        })
      },
    )
  }
  let tables = [("Ring", "\"k\", \"st\""), ("Bell", "\"st\", \"on\"")]
  for how in ["completed", "failed", "due"] {
    came(
      "it is \{how}: the bell is on, then its rings are taken",
      "1 h, 2 h | d 1",
      bells(how == "due"),
      tables,
      async fn(t) {
        let id = t.seed(bell, [
          @trial.holds(bell.f.on, false),
          @trial.holds(bell.f.at, start.plus(@m.minutes(5))),
          @trial.holds(bell.f.st, P),
        ])
        for k in [1L, 2L] {
          ignore(
            t.seed(ring_, [
              @trial.holds(ring_.f.bell, id),
              @trial.holds(ring_.f.k, k),
              @trial.holds(ring_.f.st, P),
            ]),
          )
        }
        if how == "due" {
          t.pass(@m.minutes(6))
        } else {
          ignore(
            t
            .app()
            .dispatch(pull, by=t.door().system("c"), [pull.f.bell.to(id)]),
          )
          t.answers(
            ask_outside,
            id,
            if how == "completed" {
              Completed([ask_outside.f.no.to(1L)])
            } else {
              Failed(code="no", message="no")
            },
          )
        }
      },
    )
  }
}

///|
async test "a rule goes by the caller's own row" {
  let hall_man = @m.callers("hall_man", of=hall, never_stops="for this example")
  let mine = ask_(hall_man)
  let f = stool.f
  let one = async fn(
    name : String,
    expect : String,
    rules : (Ask_, @m.Me[Ask_, Hall]) -> Array[@m.Step[Ask_]],
  ) {
    let m = stools_module([], more=[mine.part()], wires=w => {
      w.when_asked(mine, rules)
    })
    came(name, expect, m, stool_tables, async fn(t) {
      let (id, all) = seated(t, 3L, [(1L, 1L, 0L, P), (2L, 2L, 0L, P)])
      let by = t.door().signed_in(hall_man, id, until=start.plus(@m.days(1)))
      ignore(
        t
        .app()
        .dispatch(mine, by~, [
          mine.f.hall.to(id),
          mine.f.one.to(all[0]),
          mine.f.two.to(all[1]),
        ]),
      )
    })
  }
  let given = (
    i : Ask_,
    me : @m.Me[Ask_, Hall],
    from : @m.Field[Hall, Int64, @m.Mutable],
    place : Int32?,
  ) => {
    ignore(i)
    @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
      in_its_turn(
        hall_pen,
        place,
        @m.always(stool_pen.apply(x.set(f.m, me[from]))),
      )
    })
  }
  one(
    "he is told a number, then a stool is given his",
    "1 1 9 p, 2 2 0 p | 9 0",
    (i, me) => [most_is(i, 9L, Some(0)), given(i, me, hall.f.most, Some(1))],
  )
  one("a stool is given his, and nothing is said", "needs an order", (i, me) => {
    [most_is(i, 9L, None), given(i, me, hall.f.most, None)]
  })
  one(
    "a stool is given the one he had, then he is told another",
    "1 1 3 p, 2 2 0 p | 9 0",
    (i, me) => [most_is(i, 9L, Some(1)), given(i, me, hall.f.most, Some(0))],
  )
  // Each stool is given his total, and moves it.
  let total = (
    at : @m.Field[Ask_, @m.Id[Stool], @m.Found],
    me : @m.Me[Ask_, Hall],
    place : Int32?,
  ) => {
    @m.at(stool, e => @m.by_id(e[at]), (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(stool_pen.apply(x.set(f.n, me[hall.f.sum]))),
      )
    })
  }
  one("two are given his total and move it", "needs an order", (i, me) => {
    [total(i.one, me, None), total(i.two, me, None)]
  })
  one(
    "two are given his total, one after the other",
    "1 3 0 p, 2 5 0 p | 3 0",
    (i, me) => [total(i.one, me, Some(0)), total(i.two, me, Some(1))],
  )
}

///|
async test "which row it is hangs on what one before changes" {
  let f = stool.f
  let two = [(1L, 0L, 0L, P), (2L, 0L, 0L, P)]
  // The first one where the hall has got a number by now, and else the second.
  let either = (i : Ask_, place : Int32?) => {
    @m.at(
      stool,
      e => {
        @m.by_id(
          @m.choose(
            e[i.hall.then(hall.f.most)].at_least(@m.lit(1L)),
            e[i.one],
            e[i.two],
          ),
        )
      },
      (x, _) => {
        in_its_turn(
          hall_pen,
          place,
          @m.always(stool_pen.apply(x.set(f.n, @m.lit(7L)))),
        )
      },
    )
  }
  let first_gets = (i : Ask_, n : Int64) => {
    @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
      @m.always(stool_pen.apply(x.set(f.n, @m.lit(n))))
    })
  }
  asked("it is the first by then", "1 7 0 p, 2 0 0 p | 5 0", two, i => {
    [most_is(i, 5L, Some(0)), either(i, Some(1))]
  })
  asked("nothing is said of the two", "needs an order", two, i => {
    [most_is(i, 5L, None), either(i, None)]
  })
  asked("it is still the second", "1 0 0 p, 2 7 0 p | 5 0", two, i => {
    [most_is(i, 5L, Some(1)), either(i, Some(0))]
  })
  // The first may be the one as well, so the two may write one cell.
  asked(
    "another gives the first a number, and nothing is said of it",
    "needs an order",
    two,
    i => [most_is(i, 5L, Some(0)), either(i, Some(1)), first_gets(i, 4L)],
  )
}

///|
async test "of which hall the stools are hangs on what one before changes" {
  // Two halls: the stools of either, each of which is given the total of its hall and moves it.
  let f = stool.f
  let of_either = (i : Ask_, in_order : Bool) => {
    @m.each(
      stool,
      within=f.hall,
      of=e => {
        @m.choose(
          e[i.hall.then(hall.f.most)].at_least(@m.lit(1L)),
          e[i.one.then(f.hall)],
          e[i.two.then(f.hall)],
        )
      },
      where_=(_, _) => @m.lit(true),
      through=if in_order {
        stool_pen.rows_in_turn(by=[f.k.rising()])
      } else {
        @m.any_order(why="for this example")
      },
      (x, _) => {
        hall_pen.in_turn(
          place=1,
          @m.always(stool_pen.apply(x.set(f.n, x[f.hall.then(hall.f.sum)]))),
        )
      },
    )
  }
  for
    in_order, expect in {
      false: "needs an order",
      true: "1 3 0 p, 2 5 0 p, 3 4 0 p | 0 0, 5 0",
    } {
    let m = stools_module([], more=[asks_of.part()], wires=w => {
      w.when_asked(asks_of, (i, _) => {
        [most_is(i, 5L, Some(0)), of_either(i, in_order)]
      })
    })
    came("the stools of either hall, \{in_order}", expect, m, stool_tables, async fn(
      t,
    ) {
      let (one, first) = seated(t, 0L, [(1L, 1L, 0L, P), (2L, 2L, 0L, P)])
      let (_, second) = seated(t, 0L, [(3L, 4L, 0L, P)])
      ignore(
        t
        .app()
        .dispatch(asks_of, by=t.door().system("c"), [
          asks_of.f.hall.to(one),
          asks_of.f.one.to(first[0]),
          asks_of.f.two.to(second[0]),
        ]),
      )
    })
  }
}

///|
/// A new stool with this number, or the one there is.
fn sure_of(i : Ask_, k : Int64, n : Int64, place : Int32?) -> @m.Step[Ask_] {
  let f = stool.f
  @m.at(
    stool,
    e => {
      stool_pen.or_born([f.hall.matches(e[i.hall]), f.k.matches(@m.lit(k))], [
        f.n.from(@m.lit(n)),
        f.m.from(@m.lit(0L)),
        f.st.born(P),
      ])
    },
    (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(stool_pen.apply(x.set(f.m, @m.lit(1L)))),
      )
    },
  )
}

///|
async test "two would make a row with one key, each with a number of its own" {
  let f = stool.f
  let big = (i : Ask_, place : Int32?) => {
    takes_where(i, stool_pen, (x, _) => x[f.n].at_least(@m.lit(2L)), place)
  }
  asked(
    "the first makes it, and all with a great number are taken afterwards",
    "0 1 0 p, 7 2 1 h | 0 0",
    [(0L, 1L, 0L, P)],
    i => {
      [
        sure_of(i, 7L, 2L, Some(0)),
        sure_of(i, 7L, 1L, Some(1)),
        big(i, Some(2)),
      ]
    },
  )
  asked(
    "nothing is said of those with a great number",
    "needs an order",
    [(0L, 1L, 0L, P)],
    i => {
      [sure_of(i, 7L, 2L, Some(0)), sure_of(i, 7L, 1L, Some(1)), big(i, None)]
    },
  )
}

///|
/// For each stool with this number, one with the next.
fn next_of(i : Ask_, k : Int64, place : Int32?) -> @m.Step[Ask_] {
  let f = stool.f
  @m.each(
    stool,
    within=f.hall,
    of=e => e[i.hall],
    where_=(x, _) => x[f.k].equals(@m.lit(k)),
    through=stool_pen.rows_in_turn(by=[f.k.rising()]),
    (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(
          stool_pen.births(_ => {
            [
              f.hall.from(x[f.hall]),
              f.k.from(x[f.k] + @m.lit(1L)),
              f.n.from(x[f.n] + @m.lit(1L)),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        ),
      )
    },
  )
}

///|
async test "what one makes the next goes through, ten times over" {
  let one = [(0L, 0L, 0L, P)]
  asked(
    "each after the one before",
    "0 0 0 p, 1 1 0 p, 2 2 0 p, 3 3 0 p, 4 4 0 p, 5 5 0 p, 6 6 0 p, 7 7 0 p, 8 8 0 p, 9 9 0 p, 10 10 0 p | 0 0",
    one,
    i => Array::makei(10, k => next_of(i, k.to_int64(), Some(k))),
  )
  asked("of the last one nothing is said", "needs an order", one, i => {
    Array::makei(10, k => {
      next_of(i, k.to_int64(), if k == 9 { None } else { Some(k) })
    })
  })
}

///|
async test "a row that is made and moved on in one layer" {
  // What comes of its birth asks what has become of it.
  let f = stool.f
  let held_by_now = (w : @m.Wiring) => {
    w.on(stool.born(), [
      @m.at(stool, _ => @m.own_row(), (x, _) => {
        @m.when(
          x[f.st].among([H]),
          stool_pen.apply(x.set(f.m, x[f.hall.then(hall.f.sum)])),
        ).otherwise(stool_pen.apply(x.set(f.m, @m.lit(9L))))
      }),
    ])
  }
  let makes = (i : Ask_, place : Int32?) => next_of(i, 1L, place)
  asked(
    "it is made, then taken with all that are free",
    "1 2 0 h, 2 3 5 h | 0 0",
    [(1L, 2L, 0L, P)],
    i => {
      [
        makes(i, Some(0)),
        takes_where(i, stool_pen, (x, _) => x[f.st].among([P]), Some(1)),
      ]
    },
    wires=held_by_now,
  )
  asked(
    "all that are free are taken, then it is made",
    "1 2 0 h, 2 3 9 p | 0 0",
    [(1L, 2L, 0L, P)],
    i => {
      [
        makes(i, Some(1)),
        takes_where(i, stool_pen, (x, _) => x[f.st].among([P]), Some(0)),
      ]
    },
    wires=held_by_now,
  )
}

///|
/// Makes a stool in the hall of the first, once the hall has a number, and else in that of the second.
/// `n`: what it is given. It meets the one that gives the hall its number, and `in_a_set` one that goes through the
/// stools as well.
fn makes_in_either(
  i : Ask_,
  n : (@m.Event[Stool, Ask_]) -> @m.Expr[Stool, Ask_, Int64],
  place : Int32,
  in_a_set~ : Bool,
) -> @m.Step[Ask_] {
  let f = stool.f
  @m.at(stool, e => @m.by_id(e[i.one]), (_, e) => {
    let made = @m.always(
      stool_pen.births(_ => {
        [
          f.hall.from(
            @m.choose(
              e[i.hall.then(hall.f.most)].at_least(@m.lit(1L)),
              e[i.one.then(f.hall)],
              e[i.two.then(f.hall)],
            ),
          ),
          f.k.from(@m.lit(9L)),
          f.n.from(n(e)),
          f.m.from(@m.lit(0L)),
          f.st.born(P),
        ]
      }),
    )
    hall_pen.in_turn(
      place~,
      if in_a_set {
        stool_pen.in_turn(place~, made)
      } else {
        made
      },
    )
  })
}

///|
/// The same as `asked`, with a second hall in which the last stool stands.
async fn asked_of_two(
  name : String,
  expect : String,
  rules : (Ask_) -> Array[@m.Step[Ask_]],
) -> Unit {
  let m = stools_module([], more=[asks_of.part()], wires=w => {
    w.when_asked(asks_of, (i, _) => rules(i))
  })
  came(name, expect, m, stool_tables, async fn(t) {
    let (one, first) = seated(t, 0L, [(1L, 1L, 0L, P)])
    let (_, second) = seated(t, 0L, [(3L, 4L, 0L, P)])
    ignore(
      t
      .app()
      .dispatch(asks_of, by=t.door().system("c"), [
        asks_of.f.hall.to(one),
        asks_of.f.one.to(first[0]),
        asks_of.f.two.to(second[0]),
      ]),
    )
  })
}

///|
/// Two halls, and it is said that they are not one.
priv struct Beside_ {
  here : @m.Field[Beside_, @m.Id[Hall], @m.Found]
  there : @m.Field[Beside_, @m.Id[Hall], @m.Found]
}

///|
let beside_ : @m.Interaction[Beside_, Unit, @m.System] = @m.interaction(
  "Beside",
  who=@m.system,
  outcome=@m.done(),
  i => {
    here: i.arg_row(
      "here_id",
      hall.name,
      missing=no,
      on_its_own="for this example",
    ),
    there: i.arg_row(
      "there_id",
      hall.name,
      missing=no,
      on_its_own="for this example",
    ),
  },
  checks=i => {
    [@m.check(e => e[i.here].equals(e[i.there]).negate(), or_refuse=no)]
  },
)

///|
/// In which hall the new stool stands is not told before the first hall has its number. But whichever it is, a rule about
/// the stools of the one hall has nothing to do with it unless it stands there. That is told by the rows and not by the
/// columns, so it is said of the two rules who is first, though neither finds what the other changes.
async test "a new row that is one of a set stands where the set is" {
  let f = stool.f
  let rules = (i : Beside_, places : (Int32, Int32)) => {
    [
      @m.at(hall, e => @m.by_id(e[i.here]), (x, _) => {
        in_its_turn(
          hall_pen,
          Some(0),
          @m.always(hall_pen.apply(x.set(hall.f.most, @m.lit(5L)))),
        )
      }),
      @m.at(hall, e => @m.by_id(e[i.here]), (_, e) => {
        // It goes by the number of the hall, and the one after it goes through the stools.
        hall_pen.in_turn(
          place=1,
          stool_pen.in_turn(
            place=1,
            @m.always(
              stool_pen.births(_ => {
                [
                  f.hall.from(
                    @m.choose(
                      e[i.here.then(hall.f.most)].at_least(@m.lit(1L)),
                      e[i.here],
                      e[i.there],
                    ),
                  ),
                  f.k.from(@m.lit(9L)),
                  f.n.from(@m.lit(2L)),
                  f.m.from(@m.lit(0L)),
                  f.st.born(P),
                ]
              }),
            ),
          ),
        )
      }),
      @m.each(
        stool,
        within=f.hall,
        of=e => e[i.here],
        where_=(_, _) => @m.lit(true),
        rows=@m.WithNew,
        (x, _) => {
          in_its_turn(
            stool_pen,
            Some(places.0),
            @m.always(stool_pen.apply(x.set(f.n, @m.lit(7L)))),
          )
        },
      ),
      @m.each(
        stool,
        within=f.hall,
        of=e => e[i.there],
        where_=(_, _) => @m.lit(true),
        through=stool_pen.rows_in_turn(by=[f.k.rising()]),
        rows=@m.OnlyOld,
        (x, _) => {
          in_its_turn(
            stool_pen,
            Some(places.1),
            @m.always(stool_pen.apply(x.set(f.n, x[f.hall.then(hall.f.sum)]))),
          )
        },
      ),
    ]
  }
  let ends = "1 7 0 p, 3 4 0 p, 9 7 0 p | 0 0, 5 0"
  for one in [((2, 2), "needs an order"), ((2, 3), ends), ((3, 2), ends)] {
    let m = stools_module([], more=[beside_.part()], wires=w => {
      w.when_asked(beside_, (i, _) => rules(i, one.0))
    })
    came("beside", one.1, m, stool_tables, async fn(t) {
      let (one, _) = seated(t, 0L, [(1L, 1L, 0L, P)])
      let (other, _) = seated(t, 0L, [(3L, 4L, 0L, P)])
      ignore(
        t
        .app()
        .dispatch(beside_, by=t.door().system("c"), [
          beside_.f.here.to(one),
          beside_.f.there.to(other),
        ]),
      )
    })
  }
}

///|
async test "what a new row is given hangs on what one before changes" {
  let f = stool.f
  // The hall it is made in: the total of either may be moved.
  let two = (_ : @m.Event[Stool, Ask_]) => @m.lit(2L)
  asked_of_two(
    "it is made in the first hall by then",
    "1 1 0 p, 3 4 0 p, 9 2 0 p | 0 0, 5 0",
    i => [most_is(i, 5L, Some(0)), makes_in_either(i, two, 1, in_a_set=false)],
  )
  // It is given what the hall has got by then, and is taken with those that have as much. What it does
  // to be taken, and what comes of that, is told from that number.
  asked_of_two(
    "it is given the number, then all with a great one are taken",
    "1 1 0 p, 3 4 0 p, 9 5 0 h | 0 0, 5 0",
    i => {
      [
        most_is(i, 5L, Some(0)),
        makes_in_either(i, e => e[i.hall.then(hall.f.most)], 1, in_a_set=true),
        @m.each(
          stool,
          within=f.hall,
          of=e => e[i.hall],
          where_=(x, _) => x[f.n].at_least(@m.lit(5L)),
          through=@m.any_order(why="each on its own"),
          (x, _) => {
            in_its_turn(
              stool_pen,
              Some(2),
              @m.always(
                stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
              ),
            )
          },
        ),
      ]
    },
  )
}

///|
async test "a new row is given what the row it comes of has afterwards" {
  let f = stool.f
  asked(
    "one more, and as many for the next",
    "1 3 0 p, 2 3 0 p | 0 0",
    [(1L, 2L, 0L, P)],
    i => {
      [
        @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
          @m.always(
            stool_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)), more=[
              stool_pen.born(after => {
                [
                  f.hall.from(after[f.hall]),
                  f.k.from(after[f.k] + @m.lit(1L)),
                  f.n.from(after[f.n]),
                  f.m.from(@m.lit(0L)),
                  f.st.born(P),
                ]
              }),
            ]),
          )
        }),
      ]
    },
  )
}

///|
async test "of whom it is asked whether he counts hangs on what one before changes" {
  // The hall of either stool: only the first has a number, and only once it has been given one.
  let open_hall = @m.callers("open_hall", of=hall, live=me => {
    [(me[hall.f.most].at_least(@m.lit(1L)), nobody_in)]
  })
  let f = stool.f
  let taken = (i : Ask_, place : Int32?) => {
    @m.at(stool, e => @m.by_id(e[i.two]), (x, e) => {
      in_its_turn(
        hall_pen,
        place,
        @m.when(
          open_hall.is_live(
            @m.choose(
              e[i.hall.then(hall.f.most)].at_least(@m.lit(1L)),
              e[i.one.then(f.hall)],
              e[i.two.then(f.hall)],
            ),
          ),
          stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="the hall is shut")),
      )
    })
  }
  asked_of_two("the first counts by then", "1 1 0 p, 3 4 0 h | 0 0, 5 0", i => {
    [most_is(i, 5L, Some(0)), taken(i, Some(1))]
  })
  asked_of_two("nothing is said of the two", "needs an order", i => {
    [most_is(i, 5L, None), taken(i, None)]
  })
  asked_of_two(
    "it is still the second, that does not",
    "1 1 0 p, 3 4 0 p | 0 0, 5 0",
    i => [most_is(i, 5L, Some(1)), taken(i, Some(0))],
  )
}

///|
async test "one row of a set moves the total that the others ask for" {
  let f = stool.f
  // The first is in the total and moves it; the second only asks for it. The first finds 3 in any case, and the
  // second finds 3 or 1.
  for
    one in [
      (@m.any_order(why="for this example"), "needs an order"),
      (stool_pen.rows_in_turn(by=[f.k.rising()]), "1 1 3 h, 2 2 1 p | 0 0"),
      (stool_pen.rows_in_turn(by=[f.k.falling()]), "1 1 3 h, 2 2 3 p | 0 0"),
    ] {
    asked(
      "each is given its place and is told the total",
      one.1,
      [(1L, 3L, 0L, H), (2L, 1L, 1L, P)],
      i => {
        [
          @m.each(
            stool,
            within=f.hall,
            of=e => e[i.hall],
            where_=(_, _) => @m.lit(true),
            through=one.0,
            (x, _) => {
              @m.always(
                stool_pen.apply(x.set(f.n, x[f.k]), more=[
                  x.set(f.m, x[f.hall.then(hall.f.sum)]),
                ]),
              )
            },
          ),
        ]
      },
      counted=[H],
    )
  }
  // Both are in the total.
  asked(
    "both move the total and ask for it",
    "needs an order",
    [(1L, 3L, 0L, H), (2L, 1L, 1L, H)],
    i => {
      [
        @m.each(
          stool,
          within=f.hall,
          of=e => e[i.hall],
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="for this example"),
          (x, _) => {
            @m.always(stool_pen.apply(x.set(f.n, x[f.hall.then(hall.f.sum)])))
          },
        ),
      ]
    },
    counted=[H],
  )
}

///|
/// The same where of whom they ask is one or the other.
async test "the rows of a set ask of one of two halls, and one of them moves what it is asked for" {
  let f = stool.f
  let few_in = @m.callers("few_in", of=hall, live=me => {
    [(me[hall.f.sum].less(@m.lit(3L)), nobody_in)]
  })
  for
    one in [
      (@m.any_order(why="for this example"), "needs an order"),
      // Each finds two in the total. The first is passed by where it is after the second.
      (stool_pen.rows_in_turn(by=[f.k.rising()]), "refused"),
      (stool_pen.rows_in_turn(by=[f.k.falling()]), "1 2 0 h, 2 1 0 h | 0 0"),
    ] {
    let m = stools_module([], counted=[H], more=[asks_of.part()], wires=w => {
      w.when_asked(asks_of, (i, _) => {
        [
          @m.each(
            stool,
            within=f.hall,
            of=e => e[i.hall],
            where_=(_, _) => @m.lit(true),
            through=one.0,
            (x, e) => {
              @m.when(
                few_in.is_live(
                  @m.choose(
                    e[i.one.then(f.n)].at_least(@m.lit(9L)),
                    e[i.one.then(f.hall)],
                    e[i.two.then(f.hall)],
                  ),
                ),
                stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
              ).otherwise(@m.skip(why="there are enough"))
            },
          ),
        ]
      })
    })
    came("each asks whether there are few", one.1, m, stool_tables, async fn(
      t,
    ) {
      let (id, all) = seated(t, 0L, [(1L, 2L, 0L, H), (2L, 1L, 0L, P)])
      ignore(
        t
        .app()
        .dispatch(asks_of, by=t.door().system("c"), [
          asks_of.f.hall.to(id),
          asks_of.f.one.to(all[0]),
          asks_of.f.two.to(all[1]),
        ]),
      )
    })
  }
}

///|
/// A stool that is made and taken at once. What comes of its having been taken is told before it is
/// there: about which others that is, about itself, and about what it causes in its turn.
async test "what is caused by a row that is only to be made is told as well" {
  let f = stool.f
  let made = (i : Ask_) => {
    [
      @m.at(
        stool,
        e => {
          stool_pen.or_born(
            [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(9L))],
            [f.n.from(@m.lit(4L)), f.m.from(@m.lit(0L)), f.st.born(P)],
          )
        },
        (x, _) => {
          @m.always(
            stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
          )
        },
      ),
    ]
  }
  let three = [(1L, 1L, 0L, P), (2L, 5L, 0L, P), (3L, 2L, 0L, H)]
  asked(
    "those with less than it has are dropped",
    "1 1 0 d, 2 5 0 p, 3 2 0 d, 9 4 0 h | 0 0",
    three,
    made,
    wires=w => {
      w.on(f.st.enters(H), [
        @m.each(
          stool,
          within=f.hall,
          of=e => e[f.hall],
          where_=(x, e) => x[f.n].less(e[f.n]),
          through=@m.any_order(why="each on its own"),
          (x, _) => {
            @m.always(
              stool_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
            )
          },
        ),
      ])
    },
  )
  asked(
    "it makes another by itself, and that one gives the hall a number",
    "1 1 0 p, 2 5 0 p, 3 2 0 h, 9 4 0 h, 109 4 0 p | 4 0",
    three,
    made,
    wires=w => {
      w.on(f.st.enters(H), [
        @m.at(stool, _ => @m.own_row(), (x, _) => {
          @m.always(
            stool_pen.births(_ => {
              [
                f.hall.from(x[f.hall]),
                f.k.from(x[f.k] + @m.lit(100L)),
                f.n.from(x[f.n]),
                f.m.from(@m.lit(0L)),
                f.st.born(P),
              ]
            }),
          )
        }),
      ])
      w.on(stool.born(), [
        @m.at(hall, e => @m.by_id(e[f.hall]), (x, e) => {
          @m.when(
            e[f.k].at_least(@m.lit(100L)),
            hall_pen.apply(x.set(hall.f.most, e[f.n])),
          ).otherwise(@m.skip(why="it is one of the first"))
        }),
      ])
    },
  )
}

///|
/// Of every stool of the hall it is asked whether it has been made in this dispatch, and those that
/// have get a mark.
fn[V] marks_new(
  of_ : (@m.Event[Stool, V]) -> @m.Expr[Stool, V, @m.Id[Hall]],
  rows : @m.Rows,
  place? : Int32,
) -> @m.Step[V] {
  let f = stool.f
  @m.each(
    stool,
    within=f.hall,
    of=of_,
    where_=(_, _) => @m.lit(true),
    through=stool_pen.rows_in_turn(by=[f.k.rising()]),
    rows~,
    (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.when(x.newborn(), stool_pen.apply(x.set(f.m, @m.lit(7L)))).otherwise(
          @m.skip(why="it was there before"),
        ),
      )
    },
  )
}

///|
/// It does not matter which rule has made it, nor in which layer: whoever sees it sees that it is new.
/// Whoever does not see it does not take another for it either.
async test "a row is new to all that see it, and to nobody who does not" {
  let f = stool.f
  let two = [(1L, 1L, 0L, P), (2L, 5L, 0L, P)]
  let made = (i : Ask_, place : Int32?) => {
    @m.at(hall, e => @m.by_id(e[i.hall]), (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(
          stool_pen.births(_ => {
            [
              f.hall.from(x.id()),
              f.k.from(@m.lit(9L)),
              f.n.from(@m.lit(4L)),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        ),
      )
    })
  }
  let there = "1 1 0 p, 2 5 0 p, 9 4 0 p | 0 0"
  let marked = "1 1 0 p, 2 5 0 p, 9 4 7 p | 0 0"
  asked("asked in the next layer", marked, two, i => [made(i, None)], wires=w => {
    w.on(stool.born(), [marks_new(e => e[f.hall], WithNew)])
  })
  for one in [(0, 1, marked), (1, 0, there)] {
    asked("asked in the same layer, and it is said who is first", one.2, two, i => {
      [made(i, Some(one.0)), marks_new(e => e[i.hall], WithNew, place=one.1)]
    })
  }
  asked("nothing is said of the two", "needs an order", two, i => {
    [made(i, None), marks_new(e => e[i.hall], WithNew)]
  })
  asked("nothing is said, and only the old ones are asked", there, two, i => {
    [made(i, None), marks_new(e => e[i.hall], OnlyOld)]
  })
}

///|
/// Every stool of the hall gets another mark, whether this dispatch has made it or not.
fn[V] marks_all(
  of_ : (@m.Event[Stool, V]) -> @m.Expr[Stool, V, @m.Id[Hall]],
  place? : Int32,
) -> @m.Step[V] {
  let f = stool.f
  @m.each(
    stool,
    within=f.hall,
    of=of_,
    where_=(_, _) => @m.lit(true),
    rows=@m.WithNew,
    (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(stool_pen.apply(x.set(f.m, @m.lit(5L)))),
      )
    },
  )
}

///|
/// Nothing makes a row new that was there before, and one that this dispatch has made is new to all. So what is
/// done to new rows alone is not done to the others, whatever the other rule does to those. An order is asked for all the
/// same, for both write one column; and whichever it is, the old rows come to the same.
async test "what is done to new rows alone meets nobody at a row that was there before" {
  let f = stool.f
  let two = [(1L, 1L, 0L, P), (2L, 5L, 0L, P)]
  asked(
    "nobody makes any, and nothing is said",
    "needs an order",
    two,
    i => [marks_new(e => e[i.hall], WithNew), marks_all(e => e[i.hall])],
    asks="Ask#1 ; Ask#2: Stool.m",
  )
  for places in [(0, 1), (1, 0)] {
    asked("nobody makes any", "1 1 5 p, 2 5 5 p | 0 0", two, i => {
      [
        marks_new(e => e[i.hall], WithNew, place=places.0),
        marks_all(e => e[i.hall], place=places.1),
      ]
    })
  }
  let made = (i : Ask_) => {
    @m.at(hall, e => @m.by_id(e[i.hall]), (x, _) => {
      @m.always(
        stool_pen.births(_ => {
          [
            f.hall.from(x.id()),
            f.k.from(@m.lit(9L)),
            f.n.from(@m.lit(4L)),
            f.m.from(@m.lit(0L)),
            f.st.born(P),
          ]
        }),
      )
    })
  }
  // One made in the layer before is there by now, and it is new.
  asked("one is made first", "needs an order", two, i => [made(i)], wires=w => {
    w.on(stool.born(), [
      marks_new(e => e[f.hall], WithNew),
      marks_all(e => e[f.hall]),
    ])
  })
  for one in [((0, 1), 5), ((1, 0), 7)] {
    asked(
      "one is made first, and it is said who is first of the two",
      "1 1 5 p, 2 5 5 p, 9 4 \{one.1} p | 0 0",
      two,
      i => [made(i)],
      wires=w => {
        w.on(stool.born(), [
          marks_new(e => e[f.hall], WithNew, place=one.0.0),
          marks_all(e => e[f.hall], place=one.0.1),
        ])
      },
    )
  }
  let to_new = (new : Bool, place : Int32?) => {
    @m.at(stool, _ => @m.own_row(), (x, _) => {
      let is_new = x.newborn()
      let cases = @m.when(
        if new {
          is_new
        } else {
          is_new.negate()
        },
        stool_pen.apply(x.set(f.m, @m.lit(if new { 7L } else { 5L }))),
      ).otherwise(@m.skip(why="it is for the other rule"))
      in_its_turn(stool_pen, place, cases)
    })
  }
  let marked = "1 1 0 p, 2 5 0 p, 9 4 7 p | 0 0"
  for
    one in [
      (None, None, "needs an order"),
      (Some(0), Some(1), marked),
      (Some(1), Some(0), marked),
    ] {
    asked(
      "one is for the new and the other for the old",
      one.2,
      two,
      i => [made(i)],
      wires=w => w.on(stool.born(), [to_new(true, one.0), to_new(false, one.1)]),
    )
  }
}

///|
/// Each of a set makes another row and gives it of what is left, and how much is left is told by what
/// those before it in the set have made. The first gets all it asks for and the second what remains.
async test "each of a set makes a row with what those before it have left" {
  let f = stool.f
  let shares = (from_ : Int64) => {
    (i : Ask_) => {
      [
        @m.each(
          stool,
          within=f.hall,
          of=e => e[i.hall],
          where_=(_, _) => @m.lit(true),
          through=stool_pen.rows_in_turn(by=[f.k.rising()]),
          rows=@m.OnlyOld,
          (x, _) => {
            // The hall holds so many altogether, those that are asked for included.
            let left = @m.lit(from_) - x[f.hall.then(hall.f.sum)]
            @m.when(
              left.more(@m.lit(0L)),
              stool_pen.births(_ => {
                [
                  f.hall.from(x[f.hall]),
                  f.k.from(x[f.k] + @m.lit(10L)),
                  f.n.from(@m.choose(x[f.n].less(left), x[f.n], left)),
                  f.m.from(@m.lit(0L)),
                  f.st.born(P),
                ]
              }),
            ).otherwise(@m.skip(why="nothing is left"))
          },
        ),
      ]
    }
  }
  let two = [(1L, 4L, 0L, P), (2L, 5L, 0L, P)]
  asked(
    "one unit is left for the second",
    "1 4 0 p, 2 5 0 p, 11 4 0 p, 12 1 0 p | 0 0",
    two,
    shares(14L),
  )
  asked(
    "nothing is left for the second",
    "1 4 0 p, 2 5 0 p, 11 4 0 p | 0 0",
    two,
    shares(13L),
  )
}

///|
/// Which hall it is cannot be told beforehand, for that goes by a number which a rule before changes. So it
/// cannot be told either which stools these are, but each of them is one by itself: what is done to the one
/// is not done to another, and nothing need be said of who is first.
async test "a set of which it cannot be told whose it is, and a new row in it" {
  let f = stool.f
  asked(
    "all of them are dropped, the new one too",
    "1 3 0 d, 2 5 0 d, 9 1 0 d | 0 0",
    [(1L, 4L, 0L, P), (2L, 5L, 0L, P)],
    i => {
      [
        @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
          in_its_turn(
            stool_pen,
            Some(0),
            @m.always(
              stool_pen.apply(x.set(f.n, @m.lit(3L)), more=[
                stool_pen.born(_ => {
                  [
                    f.hall.from(x[f.hall]),
                    f.k.from(@m.lit(9L)),
                    f.n.from(@m.lit(1L)),
                    f.m.from(@m.lit(0L)),
                    f.st.born(P),
                  ]
                }),
              ]),
            ),
          )
        }),
        @m.each(
          stool,
          within=f.hall,
          of=e => {
            @m.choose(
              e[i.one.then(f.n)].less(@m.lit(4L)),
              e[i.hall],
              e[i.one.then(f.hall)],
            )
          },
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="each on its own"),
          rows=@m.WithNew,
          (x, _) => {
            in_its_turn(
              stool_pen,
              Some(1),
              @m.always(
                stool_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
              ),
            )
          },
        ),
      ]
    },
  )
}

///|
priv enum Stay {
  In
  Left
}

///|
impl @m.Choice for Stay with fn text(self) {
  match self {
    In => "in"
    Left => "left"
  }
}

///|
impl @m.State for Stay with fn next(self) {
  match self {
    In => [Left]
    Left => []
  }
}

///|
/// A guest, his number, and the one he was known by.
priv struct Guest {
  tel : @m.Field[Guest, @m.Personal[String], @m.Mutable]
  other : @m.Field[Guest, @m.Personal[String], @m.Mutable]
  known : @m.Field[Guest, @m.Personal[String], @m.Mutable]
  stay : @m.Field[Guest, Stay, @m.Staged]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  let his = (name : String, most : Int32) => {
    c.held_by_itself(c.mutable(name, @m.personal(@m.text(least=0, most~))))
  }
  let tel = his("tel", 20)
  {
    tel,
    other: his("other", 20),
    known: his("known", 20),
    stay: c.erases(c.state("stay", all=[Stay::In, Left], born=[Stay::In]), on=[
      Stay::Left,
    ]),
  }
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
priv struct Calls {
  guest : @m.Field[Calls, @m.Id[Guest], @m.Found]
}

///|
let calls_from : @m.Interaction[Calls, Unit, @m.System] = @m.interaction(
  "Calls",
  who=@m.system,
  outcome=@m.done(),
  i => {
    guest: i.arg_row(
      "guest_id",
      guest.name,
      missing=no,
      on_its_own="for this example",
    ),
  },
)

///|
async test "one goes by the number that one before it writes" {
  let f = guest.f
  let at_guest = (
    does : (@m.Host[Guest, Calls]) -> @m.Effect[Guest, Calls],
    place : Int32?,
  ) => {
    @m.at(guest, e => @m.by_id(e[calls_from.f.guest]), (x, _) => {
      in_its_turn(guest_pen, place, @m.always(guest_pen.apply(does(x))))
    })
  }
  let takes_other = (place : Int32?) => {
    at_guest(x => x.set(f.tel, x[f.other]), place)
  }
  let is_known = (place : Int32?) => {
    at_guest(x => x.set(f.known, x[f.tel]), place)
  }
  for
    one in [
      ("the number is written first", Some(0), Some(1), "5678"),
      ("the number is written afterwards", Some(1), Some(0), "1234"),
      ("nothing is said", None, None, ""),
    ] {
    let (name, writes, reads, known) = one
    let m = stools_module([], more=[guest.part(), calls_from.part()], wires=w => {
      w.when_asked(calls_from, (_, _) => [takes_other(writes), is_known(reads)])
    })
    let expect = if known == "" { "needs an order" } else { "5678 \{known}" }
    came(name, expect, m, [("Guest", "\"tel\", \"known\"")], async fn(t) {
      let id = t.seed(guest, [
        @trial.holds(f.tel, @m.Personal::of("1234")),
        @trial.holds(f.other, @m.Personal::of("5678")),
        @trial.holds(f.known, @m.Personal::of("")),
        @trial.holds(f.stay, In),
      ])
      ignore(
        t
        .app()
        .dispatch(calls_from, by=t.door().system("c"), [
          calls_from.f.guest.to(id),
        ]),
      )
    })
  }
}

///|
/// A stool is made where there is none with this number, and it counts already for what is done along with
/// it.
async test "what is made along with a new row goes by a total that this one has moved" {
  let f = stool.f
  let sure = (i : Ask_) => {
    @m.at(
      stool,
      e => {
        stool_pen.or_born(
          [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(7L))],
          [f.n.from(@m.lit(3L)), f.m.from(@m.lit(0L)), f.st.born(P)],
        )
      },
      (x, _) => {
        @m.always(
          stool_pen.births(_ => {
            [
              f.hall.from(x[f.hall]),
              f.k.from(@m.lit(20L)),
              f.n.from(x[f.hall.then(hall.f.sum)]),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        )
      },
    )
  }
  asked(
    "there is none",
    "1 4 0 p, 7 3 0 p, 20 7 0 p | 0 0",
    [(1L, 4L, 0L, P)],
    i => [sure(i)],
  )
  asked(
    "there is one",
    "1 4 0 p, 7 5 0 p, 20 9 0 p | 0 0",
    [(1L, 4L, 0L, P), (7L, 5L, 0L, P)],
    i => [sure(i)],
  )
}

///|
/// A cushion on a stool; each has the next number of those on its stool.
struct Cushion {
  stool : @m.Field[Cushion, @m.Id[Stool], @m.Link]
  n : @m.Field[Cushion, Int64, @m.Fixed]
  nth : @m.Field[Cushion, Int64, @m.Stamped]
}

///|
let cushion_pen : @m.Pen[Cushion] = @m.pen(
  @m.name("Cushion"),
  c => {
    let stool = c.refers("stool_id", stool.name)
    {
      stool,
      n: c.col("n", @m.int),
      nth: c.sequence("nth", within=[stool.col()]),
    }
  },
  keys=c => [@m.key([c.stool.col(), c.n.col()], or_refuse=no)],
)

///|
let cushion : @m.Entity[Cushion] = cushion_pen.entity()

///|
/// A rule makes sure of a stool and puts a cushion on it: both rows are new then, and the one points at the
/// other. A second rule finds the stool and puts its own cushion there; which of them gets the first number
/// has to be said.
async test "a new row points at another that is made just before it" {
  let f = stool.f
  let puts = (n : Int64, place : Int32?) => {
    (i : Ask_) => {
      @m.at(
        stool,
        e => {
          stool_pen.or_born(
            [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(7L))],
            [f.n.from(@m.lit(1L)), f.m.from(@m.lit(0L)), f.st.born(P)],
          )
        },
        (x, _) => {
          in_its_turn(
            cushion_pen,
            place,
            in_its_turn(
              stool_pen,
              place,
              @m.always(
                cushion_pen.births(_ => {
                  [cushion.f.stool.from(x.id()), cushion.f.n.from(@m.lit(n))]
                }),
              ),
            ),
          )
        },
      )
    }
  }
  let there = "1 5, 7 1 | "
  for
    one in [
      ((Some(0), Some(1)), there + "7 3 1, 7 4 2"),
      ((Some(1), Some(0)), there + "7 3 2, 7 4 1"),
      ((None, None), "needs an order"),
    ] {
    let (places, expect) = one
    for old in [[(1L, 5L, 0L, P)], [(1L, 5L, 0L, P), (7L, 1L, 0L, P)]] {
      let m = stools_module([], more=[asks_of.part(), cushion.part()], wires=w => {
        w.when_asked(asks_of, (i, _) => {
          [puts(3L, places.0)(i), puts(4L, places.1)(i)]
        })
      })
      came(
        "two rules put a cushion on one stool",
        expect,
        m,
        [
          ("Stool", "\"k\", \"n\""),
          (
            "Cushion",
            "(SELECT \"k\" FROM \{@names.table("Stool")} s WHERE s.\"id\" = \"stool_id\"), \"n\", \"nth\"",
          ),
        ],
        async fn(t) {
          let (id, all) = seated(t, 0L, old)
          ignore(
            t
            .app()
            .dispatch(asks_of, by=t.door().system("c"), [
              asks_of.f.hall.to(id),
              asks_of.f.one.to(all[0]),
              asks_of.f.two.to(all[0]),
            ]),
          )
        },
      )
    }
  }
}

///|
/// A lamp is made in a flat, and that causes one more to each lamp of the flat with a lower number. Which number
/// the new one will be given is not told before it is made, so all lamps of the flat are held from the start.
async test "which of a set are meant hangs on a number that a new row has yet to be given" {
  let (d, s) = (flat.f, lamp.f)
  let m = levels_module(w => {
    w.when_asked(ask_all, (i, _) => {
      [
        @m.at(flat, e => @m.by_id(e[i.a]), (x, _) => {
          @m.always(
            lamp_pen.births(_ => {
              [
                s.flat.from(x.id()),
                s.k.from(@m.lit(10L)),
                s.n.from(@m.lit(0L)),
                s.st.born(P),
              ]
            }),
          )
        }),
      ]
    })
    w.on(lamp.born(), [
      @m.each(
        lamp,
        within=s.flat,
        of=e => e[s.flat],
        where_=(x, e) => x[s.no].less(e[s.no]),
        (x, _) => @m.always(lamp_pen.apply(x.set(s.n, x[s.n] + @m.lit(1L)))),
      ),
    ])
  })
  came(
    "a third lamp is made",
    "0 6 1, 1 6 2, 10 0 3",
    m,
    [("Lamp", "\"k\", \"n\", \"no\"")],
    async fn(t) {
      let house = t.seed(house, [@trial.holds(house.f.max, 0L)])
      let one = t.seed(flat, [
        @trial.holds(d.house, house),
        @trial.holds(d.nr, 0L),
        @trial.holds(d.lim, 0L),
      ])
      let lamps = []
      for k in 0L..<2L {
        lamps.push(
          t.seed(lamp, [
            @trial.holds(s.flat, one),
            @trial.holds(s.k, k),
            @trial.holds(s.n, 5L),
            @trial.holds(s.st, P),
          ]),
        )
      }
      let f = ask_all.f
      ignore(
        t
        .app()
        .dispatch(ask_all, by=t.door().system("c"), [
          f.house.to(house),
          f.a.to(one),
          f.b.to(one),
          f.s.to(lamps[0]),
          f.t.to(lamps[1]),
          f.u.to(lamps[1]),
        ]),
      )
    },
  )
}
