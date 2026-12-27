// One row, a cup, and what several pokes at once or several rules of one poke come to on it.

///|
enum Walk {
  WA
  WB
  WC
}

///|
impl @m.Choice for Walk with fn text(self) {
  match self {
    WA => "a"
    WB => "b"
    WC => "c"
  }
}

///|
impl @m.State for Walk with fn next(self) {
  match self {
    WA => [WB]
    WB => [WC]
    WC => []
  }
}

///|
struct Cup {
  n : @m.Field[Cup, Int64, @m.Mutable]
  a : @m.Field[Cup, Int64, @m.Mutable]
  b : @m.Field[Cup, Int64, @m.Mutable]
  on : @m.Field[Cup, Bool, @m.Mutable]
  walk : @m.Field[Cup, Walk, @m.Staged]
}

///|
let cup_pen : @m.Pen[Cup] = @m.pen(@m.name("Cup"), c => {
  n: c.mutable("n", @m.int),
  a: c.mutable("a", @m.int),
  b: c.mutable("b", @m.int),
  on: c.mutable("on", @m.bool),
  walk: c.state("walk", all=[WA, WB, WC], born=[WA]),
})

///|
let cup : @m.Entity[Cup] = cup_pen.entity()

///|
struct Poke {
  cup : @m.Field[Poke, @m.Id[Cup], @m.Link]
  nth : @m.Field[Poke, Int64, @m.Fixed]
  by : @m.Field[Poke, Int64, @m.Fixed]
}

///|
let poke_pen : @m.Pen[Poke] = @m.pen(@m.name("Poke"), c => {
  cup: c.refers("cup_id", cup.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
let poke : @m.Entity[Poke] = poke_pen.entity()

///|
struct PokeAll {
  cup : @m.Field[PokeAll, @m.Id[Cup], @m.Told]
  by : @m.Field[PokeAll, Array[Int64], @m.Told]
  pokes : @m.Appends[PokeAll, Poke]
}

///|
let poke_all : @m.Interaction[PokeAll, Unit, @m.System] = @m.interaction(
  "PokeAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    cup: i.arg_id("cup_id", cup.name, @m.anyones()),
    by: i.arg("by", @m.list(@m.int)),
    pokes: i.appends(poke),
  },
  decide=(_, args, i) => {
    let all = args[i.by]
    Array::makei(all.length(), n => {
      poke_pen.row(i.pokes, [
        poke.f.cup.to(args[i.cup]),
        poke.f.nth.to(n.to_int64()),
        poke.f.by.to(all[n]),
      ])
    })
  },
)

///|
type On = @m.Step[Poke]

///|
fn on_cup(
  cases : (@m.Host[Cup, Poke], @m.Event[Cup, Poke]) -> @m.Cases[Cup, Poke],
) -> On {
  @m.at(cup, e => @m.by_id(e[poke.f.cup]), cases)
}

///|
/// The same, where the one that was poked first is first. `place`: of several rules, which.
fn in_turn_on_cup(
  cases : (@m.Host[Cup, Poke], @m.Event[Cup, Poke]) -> @m.Cases[Cup, Poke],
  place~ : Int32 = 0,
) -> On {
  on_cup((x, e) => {
    cup_pen.in_turn(place~, by=[e[poke.f.nth].first_least()], cases(x, e))
  })
}

///|
/// A cup with these numbers, and one dispatch that pokes it once for each of `by`. What is there
/// afterwards: n, a, b, whether it is on, and how far it has walked. `asks`: in what the rules meet as long as nothing is
/// said of which is first. Then it is not opened, whether or not it comes to the same.
async fn cup_case(
  name : String,
  steps : Array[On],
  by : Array[Int64],
  expect : String,
  n~ : Int64 = 0L,
  a~ : Int64 = 1L,
  b~ : Int64 = 2L,
  asks~ : String = "",
) -> Unit {
  let m = @m.module_("cups", [cup.part(), poke.part(), poke_all.part()], wires=w => {
    w.on(poke.born(), steps)
  })
  let cols = "\"n\", \"a\", \"b\", \"on\", \"walk\""
  came(name, expect, m, [("Cup", cols)], asks~, async fn(t) {
    let id = t.seed(cup, [
      @trial.holds(cup.f.n, n),
      @trial.holds(cup.f.a, a),
      @trial.holds(cup.f.b, b),
      @trial.holds(cup.f.on, false),
      @trial.holds(cup.f.walk, WA),
    ])
    poked(t, id, by)
  })
}

///|
async fn poked(t : @trial.Trial, id : @m.Id[Cup], by : Array[Int64]) -> Unit {
  ignore(
    t
    .app()
    .dispatch(poke_all, by=t.door().system("c"), [
      poke_all.f.cup.to(id),
      poke_all.f.by.to(by),
    ]),
  )
}

///|
async test "two pokes, or two rules of one poke, on one cup" {
  let f = cup.f
  let one = @m.lit(1L)
  // What a rule does to the cup that was poked. Each writes what it goes by as well, and there are two pokes: it has to
  // be said which is first, also where it comes to the same either way.
  let cases : Array[
    (
      String,
      (@m.Host[Cup, Poke], @m.Event[Cup, Poke]) -> @m.Cases[Cup, Poke],
      Array[Int64],
      Int64,
      String,
      String,
    ),
  ] = [
    (
      "twice plus one",
      (x, _) => @m.always(cup_pen.apply(x.set(f.n, x[f.n] + one))),
      [1L, 1L],
      0L,
      "Cup.n",
      "2 1 2 0 a",
    ),
    (
      "plus one up to three",
      (x, _) => {
        @m.when(
          x[f.n].less(@m.lit(3L)),
          cup_pen.apply(x.set(f.n, x[f.n] + one)),
        ).otherwise(@m.skip(why="full"))
      },
      [1L, 1L],
      2L,
      "Cup.n",
      "3 1 2 0 a",
    ),
    (
      "swap twice",
      (x, _) => {
        @m.always(cup_pen.apply(x.set(f.a, x[f.b]), more=[x.set(f.b, x[f.a])]))
      },
      [1L, 1L],
      0L,
      "Cup.a, Cup.b",
      "0 1 2 0 a",
    ),
    (
      "switch twice",
      (x, _) => {
        @m.when(x[f.on], cup_pen.apply(x.set(f.on, @m.lit(false)))).otherwise(
          cup_pen.apply(x.set(f.on, @m.lit(true))),
        )
      },
      [1L, 1L],
      0L,
      "Cup.on",
      "0 1 2 0 a",
    ),
    (
      "a step twice",
      (x, _) => {
        @m.when(
          x[f.walk].among([WA]),
          cup_pen.apply(x.moves(f.walk, from=[WA], to=WB)),
        )
        .when(
          x[f.walk].among([WB]),
          cup_pen.apply(x.moves(f.walk, from=[WB], to=WC)),
        )
        .otherwise(@m.skip(why="there"))
      },
      [1L, 1L],
      0L,
      "Cup.walk",
      "0 1 2 0 c",
    ),
    (
      "only added, by different amounts",
      (x, e) => @m.always(cup_pen.apply(x.set(f.n, x[f.n] + e[poke.f.by]))),
      [3L, 4L],
      0L,
      "Cup.n",
      "7 1 2 0 a",
    ),
    // This one does not come to the same either way: the later one is the one that stays.
    (
      "overwritten by what is told",
      (x, e) => @m.always(cup_pen.apply(x.set(f.n, e[poke.f.by]))),
      [4L, 3L],
      0L,
      "Cup.n",
      "3 1 2 0 a",
    ),
  ]
  for case in cases {
    let (name, does, by, n, at, expect) = case
    cup_case(
      "\{name}, no order",
      [on_cup(does)],
      by,
      "needs an order",
      n~,
      asks="cups: Poke born#1 ; itself, for two causes: \{at}",
    )
    cup_case(name, [in_turn_on_cup(does)], by, expect, n~)
  }
  let to_b = (x : @m.Host[Cup, Poke], _ : @m.Event[Cup, Poke]) => {
    @m.when(x[f.a].equals(one), cup_pen.apply(x.set(f.b, @m.lit(7L)))).otherwise(
      @m.skip(why="no"),
    )
  }
  let to_a = (x : @m.Host[Cup, Poke], _ : @m.Event[Cup, Poke]) => {
    @m.always(cup_pen.apply(x.set(f.a, @m.lit(0L)), more=[x.set(f.n, x[f.b])]))
  }
  cup_case(
    "each writes its own column and reads the other, no order",
    [on_cup(to_b), on_cup(to_a)],
    [1L],
    "needs an order",
    asks="cups: Poke born#1 ; itself, for two causes: Cup.b | cups: Poke born#1 ; cups: Poke born#2: Cup.b, Cup.a | cups: Poke born#2 ; itself, for two causes: Cup.a, Cup.n",
  )
  cup_case(
    "each writes its own column and reads the other, the one first",
    [in_turn_on_cup(to_b), in_turn_on_cup(to_a, place=1)],
    [1L],
    "7 0 7 0 a",
  )
  cup_case(
    "each writes its own column and reads the other, the other first",
    [in_turn_on_cup(to_b, place=1), in_turn_on_cup(to_a)],
    [1L],
    "2 0 2 0 a",
  )
  let put = (place : Int32?) => {
    on_cup((x, e) => {
      in_its_turn(
        cup_pen,
        place,
        @m.when(
          e[poke.f.by].more(@m.lit(0L)),
          cup_pen.apply(x.set(f.n, x[f.n] + e[poke.f.by])),
        ).otherwise(@m.skip(why="not in")),
      )
    })
  }
  let take = (place : Int32?) => {
    on_cup((x, e) => {
      in_its_turn(
        cup_pen,
        place,
        @m.when(
          e[poke.f.by].less(@m.lit(0L)) & x[f.n].at_least(@m.lit(120L)),
          cup_pen.apply(x.set(f.n, x[f.n] + e[poke.f.by])),
        ).otherwise(@m.skip(why="not enough")),
      )
    })
  }
  cup_case(
    "put, then take what is there: no order",
    [put(None), take(None)],
    [50L, -120L],
    "needs an order",
    n=100L,
  )
  cup_case(
    "put, then take what is there: in order",
    [put(Some(0)), take(Some(1))],
    [50L, -120L],
    "30 1 2 0 a",
    n=100L,
  )
}

///|
struct Drop {
  cup : @m.Field[Drop, @m.Id[Cup], @m.Link]
  k : @m.Field[Drop, Int64, @m.Fixed]
  hit : @m.Field[Drop, Bool, @m.Mutable]
}

///|
let drop__pen : @m.Pen[Drop] = @m.pen(@m.name("Drop"), c => {
  cup: c.refers("cup_id", cup.name),
  k: c.col("k", @m.int),
  hit: c.mutable("hit", @m.bool),
})

///|
let drop_ : @m.Entity[Drop] = drop__pen.entity()

///|
/// One before it changes what the set goes by, on the side of the cause: with a higher limit a row
/// more is in it, with a lower one a row less.
async test "a set whose limit is changed by one before it" {
  for one in [(5L, 10L, "1 1, 8 1"), (10L, 5L, "1 1, 8 0")] {
    let (from, to, want) = one
    let m = @m.module_(
      "drops",
      [cup.part(), poke.part(), drop_.part(), poke_all.part()],
      wires=w => {
        w.on(poke.born(), [
          on_cup((x, e) => {
            cup_pen.in_turn(
              place=0,
              @m.always(cup_pen.apply(x.set(cup.f.n, e[poke.f.by]))),
            )
          }),
          @m.each(
            drop_,
            within=drop_.f.cup,
            of=e => e[poke.f.cup],
            if_none=None,
            where_=(d, e) => d[drop_.f.k].less(e[poke.f.cup.then(cup.f.n)]),
            through=@m.any_order(why="each on its own"),
            (d, e) => {
              cup_pen.in_turn(
                place=1,
                drop__pen.in_turn(
                  by=[e[poke.f.nth].first_least()],
                  @m.always(drop__pen.apply(d.set(drop_.f.hit, @m.lit(true)))),
                ),
              )
            },
          ),
        ])
      },
    )
    came(
      "a set up to a limit, which goes from \{from} to \{to} before it",
      want,
      m,
      [("Drop", "\"k\", \"hit\"")],
      async fn(t) {
        let id = t.seed(cup, [
          @trial.holds(cup.f.n, from),
          @trial.holds(cup.f.a, 0L),
          @trial.holds(cup.f.b, 0L),
          @trial.holds(cup.f.on, false),
          @trial.holds(cup.f.walk, WA),
        ])
        for k in [1L, 8L] {
          ignore(
            t.seed(drop_, [
              @trial.holds(drop_.f.cup, id),
              @trial.holds(drop_.f.k, k),
              @trial.holds(drop_.f.hit, false),
            ]),
          )
        }
        poked(t, id, [to])
      },
    )
  }
}
