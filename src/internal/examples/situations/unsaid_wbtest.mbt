// When it need not be said which of two rules is first: five cases, each with what has to hold
// (`src/internal/order/unsaid.mbt`). Here is one example for each of these conditions in which this one
// does not hold and the others do. It is shown each time that the order does tell: with one said, and
// with the other, it comes to something else; so with none said the dispatch is refused.

///|
/// Somebody knocks at a hall, and with it one of its stools; `nth` counts the knocks of one dispatch.
struct Knock {
  hall : @m.Field[Knock, @m.Id[Hall], @m.Link]
  at : @m.Field[Knock, @m.Id[Stool], @m.Link]
  near : @m.Field[Knock, @m.Id[Stool], @m.Link]
  nth : @m.Field[Knock, Int64, @m.Fixed]
  by : @m.Field[Knock, Int64, @m.Fixed]
}

///|
let knock_pen : @m.Pen[Knock] = @m.pen(@m.name("Knock"), c => {
  hall: c.refers("hall_id", hall.name),
  at: c.refers("at_id", stool.name),
  near: c.refers("near_id", stool.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
let knock : @m.Entity[Knock] = knock_pen.entity()

///|
struct KnockAll {
  hall : @m.Field[KnockAll, @m.Id[Hall], @m.Told]
  one : @m.Field[KnockAll, @m.Id[Stool], @m.Found]
  other : @m.Field[KnockAll, @m.Id[Stool], @m.Found]
  by : @m.Field[KnockAll, Array[Int64], @m.Told]
  rows : @m.Appends[KnockAll, Knock]
}

///|
/// The first is at the one stool and near the other, and the second is at the other and near the one. A
/// single one is at the one and near it.
let knock_all : @m.Interaction[KnockAll, Unit, @m.System] = @m.interaction(
  "KnockAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    one: i.arg_row(
      "one_id",
      stool.name,
      missing=no,
      on_its_own="for this example",
    ),
    other: i.arg_row(
      "other_id",
      stool.name,
      missing=no,
      on_its_own="for this example",
    ),
    by: i.arg("by", @m.list(@m.int)),
    rows: i.appends(knock),
  },
  decide=(_, args, i) => {
    let all = args[i.by]
    Array::makei(all.length(), n => {
      knock_pen.row(i.rows, [
        knock.f.hall.to(args[i.hall]),
        knock.f.at.to(if n == 0 { args[i.one] } else { args[i.other] }),
        knock.f.near.to(
          if n == 0 && all.length() > 1 {
            args[i.other]
          } else {
            args[i.one]
          },
        ),
        knock.f.nth.to(n.to_int64()),
        knock.f.by.to(all[n]),
      ])
    })
  },
)

///|
/// When a rule about a stool has its turn among the others, for what has caused it.
type InLine[V] = (@m.Event[Stool, V], @m.Cases[Stool, V]) -> @m.Cases[Stool, V]

///|
/// A rule about a stool, of which it is still to be said when it has its turn.
type OnStool = (InLine[Knock]) -> @m.Step[Knock]

///|
type KX = @m.Host[Stool, Knock]

///|
type KE = @m.Event[Stool, Knock]

///|
type KThen = @m.Then[Stool, Knock]

///|
/// The stools with their numbers `k`, `n`, `m` and states, and then the hall's own number and the total
/// of the `n` of all that are free or held. A stool that comes into being adds a million to the hall's
/// number, and one that is dropped adds a hundred.
async fn knocked(
  name : String,
  expect : String,
  rules : Array[@m.Step[Knock]],
  by : Array[Int64],
  stools : Array[(Int64, Int64, Int64, St)],
) -> Unit {
  let f = stool.f
  let counted = (n : Int64) => {
    @m.at(hall, e => @m.by_id(e[f.hall]), (x, _) => {
      @m.always(hall_pen.apply(x.set(hall.f.most, x[hall.f.most] + @m.lit(n))))
    })
  }
  let m = stools_module([], more=[knock.part(), knock_all.part()], wires=w => {
    w.on(knock.born(), rules)
    w.on(stool.born(), [counted(1_000_000L)])
    w.on(f.st.enters(D), [counted(100L)])
  })
  came(
    name,
    expect,
    m,
    [("Stool", "\"k\", \"n\", \"m\", \"st\""), ("Hall", "\"most\", \"sum\"")],
    async fn(t) {
      let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
      let ids = []
      for one in stools {
        ids.push(
          t.seed(stool, [
            @trial.holds(f.hall, id),
            @trial.holds(f.k, one.0),
            @trial.holds(f.n, one.1),
            @trial.holds(f.m, one.2),
            @trial.holds(f.st, one.3),
          ]),
        )
      }
      ignore(
        t
        .app()
        .dispatch(knock_all, by=t.door().system("c"), [
          knock_all.f.hall.to(id),
          knock_all.f.one.to(ids[0]),
          knock_all.f.other.to(ids[ids.length() - 1]),
          knock_all.f.by.to(by),
        ]),
      )
    },
  )
}

///|
/// The stool with this number; where there is none, nothing is done, or `missing`.
fn numbered(
  k : Int64,
  arms : (KX, KE) -> @m.Cases[Stool, Knock],
  missing~ : KThen = @m.skip(why="there is none"),
) -> OnStool {
  turn => {
    @m.at(stool, e => @m.by_key(key_of(e, @m.lit(k)), missing~), (x, e) => {
      turn(e, arms(x, e))
    })
  }
}

///|
fn key_of(
  e : KE,
  k : @m.Expr[Stool, Knock, Int64],
) -> Array[@m.Match[Stool, Knock, Stool]] {
  [stool.f.hall.matches(e[knock.f.hall]), stool.f.k.matches(k)]
}

///|
/// The stool with this number, or a new one that has `n`.
fn made_sure(
  k : Int64,
  n : (KE) -> @m.Expr[Stool, Knock, Int64],
  arms : (KX, KE) -> @m.Cases[Stool, Knock],
) -> OnStool {
  let f = stool.f
  turn => {
    @m.at(
      stool,
      e => {
        stool_pen.or_born(key_of(e, @m.lit(k)), [
          f.n.from(n(e)),
          f.m.from(@m.lit(0L)),
          f.st.born(P),
        ])
      },
      (x, e) => turn(e, arms(x, e)),
    )
  }
}

///|
/// Every stool of the hall that is free, by its number.
fn free_ones(
  arms : (KX, KE) -> @m.Cases[Stool, Knock],
  take? : Int32,
  if_none? : @m.Refusal,
) -> OnStool {
  let f = stool.f
  turn => {
    @m.each(
      stool,
      within=f.hall,
      of=e => e[knock.f.hall],
      where_=(x, _) => x[f.st].among([P]),
      through=match take {
        Some(n) => @m.only_first(n, by=f.k.rising())
        None => stool_pen.rows_in_turn(by=[f.k.rising()])
      },
      rows=@m.OnlyOld,
      if_none~,
      (x, e) => turn(e, arms(x, e)),
    )
  }
}

///|
/// All stools of the hall by their numbers, or against them.
fn all_of_them(
  arms : (KX, KE) -> @m.Cases[Stool, Knock],
  falling~ : Bool = false,
  rows~ : @m.Rows = @m.OnlyOld,
) -> OnStool {
  let f = stool.f
  turn => {
    @m.each(
      stool,
      within=f.hall,
      of=e => e[knock.f.hall],
      where_=(_, _) => @m.lit(true),
      through=stool_pen.rows_in_turn(by=[
        if falling {
          f.k.falling()
        } else {
          f.k.rising()
        },
      ]),
      rows~,
      (x, e) => turn(e, arms(x, e)),
    )
  }
}

///|
fn new_one(x : KX, k : Int64, n : Int64) -> @m.Effect[Stool, Knock] {
  let f = stool.f
  stool_pen.born(_ => {
    [
      f.hall.from(x[f.hall]),
      f.k.from(@m.lit(k)),
      f.n.from(@m.lit(n)),
      f.m.from(@m.lit(0L)),
      f.st.born(P),
    ]
  })
}

///|
fn n_is(x : KX, n : Int64) -> @m.Effect[Stool, Knock] {
  x.set(stool.f.n, @m.lit(n))
}

///|
fn m_is(x : KX, m : Int64) -> @m.Effect[Stool, Knock] {
  x.set(stool.f.m, @m.lit(m))
}

///|
fn dropped(x : KX) -> @m.Effect[Stool, Knock] {
  x.moves(stool.f.st, from=[P, H], to=D, or_refuse=no)
}

///|
let nothing : KThen = @m.skip(why="nothing is to be done")

///|
/// Two rules, the one and the other: `one_first` and `other_first` are what it comes to where the one is
/// said to be first, and where the other is. If that is the same, nothing need be said, and it comes to no
/// other then; else the dispatch is refused. `asked_for`: it is refused though it is the same, for that is
/// not told by the declaration. It does not matter which of them is listed first.
async fn[V] either(
  name : String,
  one : (InLine[V]) -> @m.Step[V],
  other : (InLine[V]) -> @m.Step[V],
  one_first : String,
  other_first : String,
  asked_for : Bool,
  run : async (String, String, Array[@m.Step[V]]) -> Unit,
) -> Unit {
  let at = (rule : (InLine[V]) -> @m.Step[V], place : Int32) => {
    rule((_, cases) => stool_pen.in_turn(place~, cases))
  }
  let one_unsaid = one((_, cases) => cases)
  let other_unsaid = other((_, cases) => cases)
  run("\{name}: the one is first", one_first, [at(one, 0), at(other, 1)])
  run("\{name}: the other is first", other_first, [at(one, 1), at(other, 0)])
  let unsaid = if one_first == other_first && !asked_for {
    one_first
  } else {
    "needs an order"
  }
  run("\{name}: nothing is said", unsaid, [one_unsaid, other_unsaid])
  run("\{name}: nothing is said, listed the other way", unsaid, [
    other_unsaid, one_unsaid,
  ])
}

///|
async fn two(
  name : String,
  one : OnStool,
  other : OnStool,
  stools : Array[(Int64, Int64, Int64, St)],
  one_first : String,
  other_first : String,
  asked_for~ : Bool = false,
) -> Unit {
  either(name, one, other, one_first, other_first, asked_for, (
    name,
    expect,
    rules,
  ) => knocked(name, expect, rules, [1L], stools))
}

///|
/// The same for one rule that is caused twice, first by the one and then by the other.
async fn twice(
  name : String,
  rule : OnStool,
  by : Array[Int64],
  stools : Array[(Int64, Int64, Int64, St)],
  one_first : String,
  other_first : String,
) -> Unit {
  let is_ = async fn(what : String, expect : String, turn : InLine[Knock]) {
    knocked("\{name}: \{what}", expect, [rule(turn)], by, stools)
  }
  is_("the one is first", one_first, (e, cases) => {
    stool_pen.in_turn(by=[e[knock.f.nth].first_least()], cases)
  })
  is_("the other is first", other_first, (e, cases) => {
    stool_pen.in_turn(by=[e[knock.f.nth].first_greatest()], cases)
  })
  is_(
    "nothing is said",
    if one_first == other_first {
      one_first
    } else {
      "needs an order"
    },
    (_, cases) => cases,
  )
}

///|
let two_free : Array[(Int64, Int64, Int64, St)] = [
  (1L, 1L, 0L, P),
  (2L, 2L, 0L, P),
]

///|
/// The first case: both write one value, or both add.
async test "two that write the same, or that add" {
  let n = stool.f.n
  let five = numbered(1L, (x, _) => @m.always(stool_pen.apply(n_is(x, 5L))))
  let adds = (by : Int64) => {
    numbered(1L, (x, _) => {
      @m.always(stool_pen.apply(x.set(n, x[n] + @m.lit(by))))
    })
  }
  two(
    "both write five", five, five, two_free, "1 5 0 p, 2 2 0 p | 0 7", "1 5 0 p, 2 2 0 p | 0 7",
  )
  two(
    "both add",
    adds(3L),
    adds(4L),
    two_free,
    "1 8 0 p, 2 2 0 p | 0 10",
    "1 8 0 p, 2 2 0 p | 0 10",
  )
  two(
    "both write five, and one tells by it what else to write",
    five,
    numbered(1L, (x, _) => {
      @m.when(
        x[n].less(@m.lit(3L)),
        stool_pen.apply(n_is(x, 5L), more=[m_is(x, 1L)]),
      ).otherwise(nothing)
    }),
    two_free,
    "1 5 0 p, 2 2 0 p | 0 7",
    "1 5 1 p, 2 2 0 p | 0 7",
  )
  two(
    "both add, and one tells by it what else to write",
    adds(3L),
    numbered(1L, (x, _) => {
      @m.when(
        x[n].less(@m.lit(3L)),
        stool_pen.apply(x.set(n, x[n] + @m.lit(4L)), more=[m_is(x, 1L)]),
      ).otherwise(nothing)
    }),
    two_free,
    "1 4 0 p, 2 2 0 p | 0 6",
    "1 8 1 p, 2 2 0 p | 0 10",
  )
  two(
    "they write two values",
    five,
    numbered(1L, (x, _) => @m.always(stool_pen.apply(n_is(x, 6L)))),
    two_free,
    "1 6 0 p, 2 2 0 p | 0 8",
    "1 5 0 p, 2 2 0 p | 0 7",
  )
  // What the row itself has and never changes is the same for both, wherever either has found the row.
  let its_number = (x : KX, _ : KE) => {
    @m.always(stool_pen.apply(x.set(n, x[stool.f.k])))
  }
  two(
    "both write the number of the row itself",
    numbered(1L, its_number),
    free_ones(its_number),
    [(1L, 7L, 0L, P), (2L, 7L, 0L, P)],
    "1 1 0 p, 2 2 0 p | 0 3",
    "1 1 0 p, 2 2 0 p | 0 3",
  )
  // A column that changes is not the same in the words of the declaration, though nobody changes it here.
  let what_m_is = numbered(1L, (x, _) => {
    @m.always(stool_pen.apply(x.set(n, x[stool.f.m])))
  })
  two(
    "both write what another column of the row is",
    what_m_is,
    what_m_is,
    two_free,
    "1 0 0 p, 2 2 0 p | 0 2",
    "1 0 0 p, 2 2 0 p | 0 2",
    asked_for=true,
  )
}

///|
/// The second case: one rule, about one row, in which the cause has no say.
async test "one rule that is caused twice" {
  let { n, k: _, hall: at_hall, .. } = stool.f
  let total = (x : KX) => x.set(n, x[at_hall.then(hall.f.sum)])
  twice(
    "it is told the total, which it moves by that",
    numbered(1L, (x, _) => @m.always(stool_pen.apply(total(x)))),
    [1L, 2L],
    two_free,
    "1 5 0 p, 2 2 0 p | 0 7",
    "1 5 0 p, 2 2 0 p | 0 7",
  )
  twice(
    "the same, and the cause tells which stool",
    turn => {
      @m.at(
        stool,
        e => {
          @m.by_key(
            key_of(e, e[knock.f.by]),
            missing=@m.skip(why="there is none"),
          )
        },
        (x, e) => turn(e, @m.always(stool_pen.apply(total(x)))),
      )
    },
    [1L, 2L],
    two_free,
    "1 3 0 p, 2 5 0 p | 0 8",
    "1 4 0 p, 2 3 0 p | 0 7",
  )
  twice(
    "it is told what the cause says",
    numbered(1L, (x, e) => @m.always(stool_pen.apply(x.set(n, e[knock.f.by])))),
    [4L, 5L],
    two_free,
    "1 5 0 p, 2 2 0 p | 0 7",
    "1 4 0 p, 2 2 0 p | 0 6",
  )
  // The one knock is at the first stool, and the other is at the second, which has too much, and so it is
  // the first for both. Whoever comes to it then makes it have too much as well.
  twice(
    "it writes that by which it is found",
    turn => {
      @m.at(
        stool,
        e => {
          @m.by_id(
            @m.choose(
              e[knock.f.at.then(n)].less(@m.lit(3L)),
              e[knock.f.at],
              e[knock.f.near],
            ),
          )
        },
        (x, e) => {
          turn(e, @m.always(stool_pen.apply(x.set(n, x[n] + @m.lit(5L)))))
        },
      )
    },
    [1L, 2L],
    [(1L, 1L, 0L, P), (2L, 5L, 0L, P)],
    "1 11 0 p, 2 5 0 p | 0 16",
    "1 6 0 p, 2 10 0 p | 0 16",
  )
}

///|
/// The third case: both bring a stool to one state, or remove it.
async test "two that bring a row to the same" {
  let { n, m, hall: at_hall, st, .. } = stool.f
  let drop = numbered(1L, (x, _) => @m.always(stool_pen.apply(dropped(x))))
  let is_one = (x : KX) => x[stool.f.k].less(@m.lit(2L))
  two(
    "both drop it", drop, drop, two_free, "1 1 0 d, 2 2 0 p | 100 2", "1 1 0 d, 2 2 0 p | 100 2",
  )
  two(
    "one drops all that are free",
    drop,
    free_ones((x, _) => @m.always(stool_pen.apply(dropped(x)))),
    two_free,
    "1 1 0 d, 2 2 0 d | 200 0",
    "1 1 0 d, 2 2 0 d | 200 0",
  )
  // Which of them does it this time is nothing to that: the same two rules, and other stools.
  let small = numbered(1L, (x, _) => {
    @m.when(x[m].less(@m.lit(1L)), stool_pen.apply(dropped(x))).otherwise(
      nothing,
    )
  })
  let free = numbered(1L, (x, _) => {
    @m.when(x[st].among([P]), stool_pen.apply(dropped(x))).otherwise(nothing)
  })
  for
    data in [
      ((1L, 1L, 0L, P), "1 1 0 d, 2 2 0 p | 100 2"),
      ((1L, 1L, 1L, P), "1 1 1 d, 2 2 0 p | 100 2"),
      ((1L, 1L, 0L, H), "1 1 0 d, 2 2 0 p | 100 2"),
      ((1L, 1L, 1L, H), "1 1 1 h, 2 2 0 p | 0 3"),
    ] {
    two(
      "one drops it where it has little, and the other where it is free",
      small,
      free,
      [data.0, (2L, 2L, 0L, P)],
      data.1,
      data.1,
    )
  }
  // The number of the stool never changes, and its id does not either: whoever does it writes the same.
  let numbered_as_it_is = numbered(1L, (x, _) => {
    @m.always(
      stool_pen.apply(dropped(x), more=[
        x.set(n, x[stool.f.k]),
        stool_pen.born(_ => {
          [
            at_hall.from(x[at_hall]),
            stool.f.k.from(x[stool.f.k] + @m.lit(6L)),
            n.from(@m.lit(1L)),
            m.from(@m.lit(0L)),
            st.born(P),
          ]
        }),
      ]),
    )
  })
  two(
    "both write along with it what never changes of it",
    numbered_as_it_is,
    numbered_as_it_is,
    [(1L, 4L, 0L, P), (2L, 2L, 0L, P)],
    "1 1 0 d, 2 2 0 p, 7 1 0 p | 1000100 3",
    "1 1 0 d, 2 2 0 p, 7 1 0 p | 1000100 3",
  )
  two(
    "both write along with it what may change of it",
    numbered(1L, (x, _) => {
      @m.always(stool_pen.apply(dropped(x), more=[x.set(m, x[n])]))
    }),
    numbered(1L, (x, _) => {
      @m.always(stool_pen.apply(dropped(x), more=[x.set(m, x[n])]))
    }),
    two_free,
    "1 1 1 d, 2 2 0 p | 100 2",
    "1 1 1 d, 2 2 0 p | 100 2",
    asked_for=true,
  )
  two(
    "one writes something else along with it",
    drop,
    numbered(1L, (x, _) => {
      @m.always(stool_pen.apply(dropped(x), more=[n_is(x, 5L)]))
    }),
    two_free,
    "refused",
    "refused",
    asked_for=true,
  )
  two(
    "one may take it instead",
    drop,
    numbered(1L, (x, _) => {
      @m.when(x[m].less(@m.lit(1L)), stool_pen.apply(dropped(x))).otherwise(
        stool_pen.apply(x.moves(st, from=[P], to=H, or_refuse=no)),
      )
    }),
    [(1L, 1L, 1L, P), (2L, 2L, 0L, P)],
    "refused",
    "1 1 1 d, 2 2 0 p | 100 2",
  )
  twice(
    "what is written along with it is told by the cause",
    numbered(1L, (x, e) => {
      @m.always(stool_pen.apply(dropped(x), more=[x.set(n, e[knock.f.by])]))
    }),
    [4L, 5L],
    two_free,
    "1 4 0 d, 2 2 0 p | 100 2",
    "1 5 0 d, 2 2 0 p | 100 2",
  )
  two(
    "one tells another stool the total that is moved by it",
    drop,
    all_of_them(falling=true, (x, _) => {
      @m.when(is_one(x), stool_pen.apply(dropped(x))).otherwise(
        stool_pen.apply(x.set(m, x[at_hall.then(hall.f.sum)])),
      )
    }),
    two_free,
    "1 1 0 d, 2 2 2 p | 100 2",
    "1 1 0 d, 2 2 3 p | 100 2",
  )
  let drop_and_make = (x : KX) => {
    stool_pen.apply(dropped(x), more=[new_one(x, 9L, 0L)])
  }
  two(
    "one adds to all others, and one is made along with it",
    numbered(1L, (x, _) => @m.always(drop_and_make(x))),
    all_of_them(rows=@m.WithNew, falling=true, (x, _) => {
      @m.when(is_one(x), drop_and_make(x)).otherwise(
        stool_pen.apply(x.set(m, x[m] + @m.lit(1L))),
      )
    }),
    two_free,
    "1 1 0 d, 2 2 1 p, 9 0 1 p | 1000100 2",
    "1 1 0 d, 2 2 1 p, 9 0 0 p | 1000100 2",
  )
  two(
    "one may write instead what the other goes by",
    numbered(1L, (x, _) => {
      @m.when(x[n].less(@m.lit(3L)), stool_pen.apply(dropped(x))).otherwise(
        nothing,
      )
    }),
    numbered(1L, (x, _) => {
      @m.when(x[m].less(@m.lit(1L)), stool_pen.apply(dropped(x))).otherwise(
        stool_pen.apply(n_is(x, 5L)),
      )
    }),
    [(1L, 1L, 1L, P), (2L, 2L, 0L, P)],
    "1 5 1 d, 2 2 0 p | 100 2",
    "1 5 1 p, 2 2 0 p | 0 7",
  )
  two(
    "one tells by it what it writes otherwise",
    drop,
    numbered(1L, (x, _) => {
      @m.when(x[st].among([P]), stool_pen.apply(dropped(x))).otherwise(
        stool_pen.apply(m_is(x, 1L)),
      )
    }),
    two_free,
    "1 1 1 d, 2 2 0 p | 100 2",
    "1 1 0 d, 2 2 0 p | 100 2",
  )
  two(
    "one drops the first that is free",
    drop,
    free_ones(take=1, (x, _) => @m.always(stool_pen.apply(dropped(x)))),
    two_free,
    "1 1 0 d, 2 2 0 d | 200 0",
    "1 1 0 d, 2 2 0 p | 100 2",
  )
  two(
    "one refuses where none is free",
    drop,
    free_ones(if_none=no, (x, _) => @m.always(stool_pen.apply(dropped(x)))),
    [(1L, 1L, 0L, P)],
    "refused",
    "1 1 0 d | 100 0",
  )
}

///|
/// Of the two both do the same to the first stool: one looks for it among all, and the other has its id. Here it
/// is named by whoever asks, for a knock that is at a stool keeps it from being removed.
async fn named(
  name : String,
  missing : @m.Then[Stool, Ask_]?,
  one_first : String,
  other_first~ : String = "2 2 0 p | 0 0",
  does~ : (@m.Host[Stool, Ask_]) -> @m.Effect[Stool, Ask_] = x => x.remove(),
) -> Unit {
  let f = stool.f
  let arms = (x : @m.Host[Stool, Ask_], _ : @m.Event[Stool, Ask_]) => {
    @m.always(stool_pen.apply(does(x)))
  }
  let looks = (turn : InLine[Ask_]) => {
    @m.each(
      stool,
      within=f.hall,
      of=e => e[asks_of.f.hall],
      where_=(x, _) => x[f.k].less(@m.lit(2L)),
      rows=@m.OnlyOld,
      (x, e) => turn(e, arms(x, e)),
    )
  }
  let has = (turn : InLine[Ask_]) => {
    @m.at(stool, e => @m.by_id(e[asks_of.f.one], missing?), (x, e) => {
      turn(e, arms(x, e))
    })
  }
  either(name, looks, has, one_first, other_first, false, (name, expect, rules) => {
    asked(name, expect, two_free, _ => rules)
  })
}

///|
async test "two that remove one row" {
  let removes = (x : KX, _ : KE) => @m.always(stool_pen.apply(x.remove()))
  let remove = numbered(2L, removes)
  let stools = [(1L, 1L, 0L, P), (2L, 2L, 0L, P)]
  named(
    "one has it by its id, and does not say what is done where it is not there",
    None,
    // It is the caller who has named it.
    "refused",
  )
  named(
    "one has it by its id, and does nothing where it is not there",
    Some(@m.skip(why="it is gone")),
    "2 2 0 p | 0 0",
  )
  named(
    "one has it by its id, and refuses where it is not there",
    Some(@m.refuse(no)),
    "refused",
  )
  named(
    "the same, and it is dropped and not removed",
    Some(@m.refuse(no)),
    "1 1 0 d, 2 2 0 p | 0 0",
    does=x => x.moves(stool.f.st, from=[P], to=D, or_refuse=no),
    other_first="1 1 0 d, 2 2 0 p | 0 0",
  )
  twice(
    "one rule removes it twice",
    remove,
    [1L, 2L],
    [..stools, (3L, 0L, 0L, P)],
    "1 1 0 p, 3 0 0 p | 0 1",
    "1 1 0 p, 3 0 0 p | 0 1",
  )
  two(
    "both have it by its key, but not by one rule",
    remove,
    numbered(2L, removes),
    stools,
    "1 1 0 p | 0 1",
    "1 1 0 p | 0 1",
    asked_for=true,
  )
  two(
    "one has it by its key, and refuses where it is not there",
    remove,
    numbered(2L, removes, missing=@m.refuse(no)),
    stools,
    "refused",
    "1 1 0 p | 0 1",
  )
  two(
    "one makes it where it is not there, and then removes it",
    remove,
    made_sure(2L, _ => @m.lit(0L), removes),
    stools,
    "made and removed",
    "1 1 0 p | 0 1",
  )
  // Whoever makes it anew asks whether it is new, and leaves it then.
  let anew = (turn : InLine[Ask_]) => {
    @m.at(
      stool,
      e => {
        stool_pen.or_born(
          [
            stool.f.hall.matches(e[asks_of.f.hall]),
            stool.f.k.matches(@m.lit(1L)),
          ],
          [
            stool.f.n.from(@m.lit(5L)),
            stool.f.m.from(@m.lit(0L)),
            stool.f.st.born(P),
          ],
        )
      },
      (x, e) => {
        turn(
          e,
          @m.when(x.newborn(), @m.skip(why="it is new")).otherwise(
            stool_pen.apply(x.remove()),
          ),
        )
      },
    )
  }
  let by_id = (turn : InLine[Ask_]) => {
    @m.at(
      stool,
      e => @m.by_id(e[asks_of.f.one], missing=@m.skip(why="it is gone")),
      (x, e) => turn(e, @m.always(stool_pen.apply(x.remove()))),
    )
  }
  either(
    "one makes it where it is not there, and leaves it if it is new",
    by_id,
    anew,
    "1 5 0 p, 2 2 0 p | 0 0",
    "2 2 0 p | 0 0",
    false,
    (name, expect, rules) => asked(name, expect, two_free, _ => rules),
  )
}

///|
/// The stool that has come into a state is there for the rule that is about it.
async test "one removes a row, and the other is about the row that has caused it" {
  let { st, .. } = stool.f
  let own = (turn : InLine[Stool]) => {
    @m.at(stool, _ => @m.own_row(), (x, e) => {
      turn(e, @m.always(stool_pen.apply(x.remove())))
    })
  }
  let by_id = (turn : InLine[Stool]) => {
    @m.at(stool, e => @m.by_id(e.id(), missing=@m.skip(why="it is gone")), (
      x,
      e,
    ) => turn(e, @m.always(stool_pen.apply(x.remove()))))
  }
  either(
    "both remove it",
    by_id,
    own,
    "BROKEN stools: Stool.st enters d#2: the Stool that caused it is gone by the time the rule comes to it (a rule about another row reads what stood in it then with `was`)",
    "2 2 0 p | 0 0",
    false,
    (name, expect, rules) => {
      asked(
        name,
        expect,
        two_free,
        i => {
          [
            @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
              @m.always(
                stool_pen.apply(x.moves(st, from=[P], to=D, or_refuse=no)),
              )
            }),
          ]
        },
        wires=w => w.on(st.enters(D), rules),
      )
    },
  )
}

///|
/// Both put a cushion on the first stool, each its own, and the cushions of a stool are numbered.
async test "two that make sure of two rows with numbers of one group" {
  let puts = (n : Int64, place : Int32?) => {
    @m.at(
      cushion,
      e => {
        cushion_pen.or_born(
          [
            cushion.f.stool.matches(e[asks_of.f.one]),
            cushion.f.n.matches(@m.lit(n)),
          ],
          [],
        )
      },
      (_, _) => {
        in_its_turn(cushion_pen, place, @m.always(@m.skip(why="it is there")))
      },
    )
  }
  let run = async fn(
    name : String,
    expect : String,
    rules : Array[@m.Step[Ask_]],
  ) {
    let m = stools_module([], more=[asks_of.part(), cushion.part()], wires=w => {
      w.when_asked(asks_of, (_, _) => rules)
    })
    came(name, expect, m, [("Cushion", "\"n\", \"nth\"")], async fn(t) {
      let (id, all) = seated(t, 0L, two_free)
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
  run("the third is first", "3 1, 4 2", [puts(3L, Some(0)), puts(4L, Some(1))])
  run("the fourth is first", "3 2, 4 1", [puts(3L, Some(1)), puts(4L, Some(0))])
  run("nothing is said", "needs an order", [puts(3L, None), puts(4L, None)])
}

///|
/// The fourth case and the fifth: a key, and who comes to have it.
async test "two that make sure of a row, or make one" {
  let m = stool.f.m
  let leave = (_ : KX, _ : KE) => @m.always(nothing)
  let mark_new = (x : KX, _ : KE) => {
    @m.when(x.newborn(), stool_pen.apply(x.set(m, x[m] + @m.lit(1L)))).otherwise(
      nothing,
    )
  }
  let sure = (k : Int64, n : Int64) => made_sure(k, _ => @m.lit(n), leave)
  let makes = (k : Int64, n : Int64) => {
    numbered(1L, (x, _) => @m.always(stool_pen.apply(new_one(x, k, n))))
  }
  let marked = made_sure(7L, _ => @m.lit(1L), mark_new)
  let both = "1 1 0 p, 2 2 0 p, 7 1 0 p | 1000000 4"
  two(
    "both would make the same",
    sure(7L, 1L),
    sure(7L, 1L),
    two_free,
    both,
    both,
  )
  let both = "1 1 0 p, 2 2 0 p, 7 1 2 p | 1000000 4"
  two(
    "both ask whether it is new, and it is to both", marked, marked, two_free, both,
    both,
  )
  twice(
    "and so where one rule asks that twice",
    marked,
    [1L, 2L],
    two_free,
    both,
    both,
  )
  two(
    "they would give it two values",
    sure(7L, 1L),
    sure(7L, 3L),
    two_free,
    "1 1 0 p, 2 2 0 p, 7 1 0 p | 1000000 4",
    "1 1 0 p, 2 2 0 p, 7 3 0 p | 1000000 6",
  )
  twice(
    "it would be given what the cause says",
    made_sure(7L, e => e[knock.f.by], leave),
    [4L, 5L],
    two_free,
    "1 1 0 p, 2 2 0 p, 7 4 0 p | 1000000 7",
    "1 1 0 p, 2 2 0 p, 7 5 0 p | 1000000 8",
  )
  two(
    "one makes sure of another, and makes this one anew",
    sure(7L, 1L),
    made_sure(8L, _ => @m.lit(1L), (x, _) => {
      @m.always(stool_pen.apply(new_one(x, 7L, 3L)))
    }),
    two_free,
    "refused",
    "1 1 0 p, 2 2 0 p, 7 3 0 p, 8 1 0 p | 2000000 7",
  )
  two(
    "both make one with one key",
    makes(7L, 1L),
    makes(7L, 3L),
    two_free,
    "refused",
    "refused",
  )
  // It looks for it among all, and not by its key, which two have by then.
  let gives_way = all_of_them((x, _) => {
    @m.when(x[stool.f.k].less(@m.lit(2L)), nothing).otherwise(
      stool_pen.apply(x.remove()),
    )
  })
  let made = "1 1 0 p, 2 5 0 p | 1000000 6"
  two(
    "one makes one with the key that the other gives up",
    makes(2L, 5L),
    gives_way,
    two_free,
    made,
    made,
  )
}
