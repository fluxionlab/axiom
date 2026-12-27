// A rule that makes sure of a row goes on with it in the same turn. Whoever has nothing said of itself and that rule
// is taken to see the row as it is born, or as that turn has left it.

///|
let wash : @m.Interaction[Wash, Unit, @m.System] = @m.interaction(
  "Wash",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_row("one", cup.name, missing=bad, on_its_own="for this example"),
    here: i.arg_row(
      "here",
      rack.name,
      missing=bad,
      on_its_own="for this example",
    ),
    there: i.arg_row(
      "there",
      rack.name,
      missing=bad,
      on_its_own="for this example",
    ),
  },
)

///|
fn washing(steps : (Wash) -> Array[@m.Step[Wash]]) -> @m.Module {
  @m.module_("cups", [rack.part(), cup.part(), wash.part()], wires=w => {
    w.when_asked(wash, (i, _) => steps(i))
  })
}

///|
/// What is told of the first two of these rules.
fn told_of_these(steps : (Wash) -> Array[@m.Step[Wash]]) -> String raise {
  let program = @check.program([washing(steps).plan(@kernel.Cap::mint())])
  guard Rules::of(program).iter().find_first(r => r.root().contains("Wash"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Wash")
  }
  tells(rules.pair(i, j))
}

///|
/// Makes sure that there is a cup 7, born with this `n`, and goes on with it.
fn sure_of_cup(
  i : Wash,
  n : Int64,
  goes_on : (@m.Host[Cup, Wash]) -> @m.Cases[Cup, Wash],
  m~ : Int64 = 0,
  place? : Int32,
) -> @m.Step[Wash] {
  let f = cup.f
  @m.at(
    cup,
    e => {
      cup_pen.or_born([f.rack.matches(e[i.here]), f.k.matches(@m.lit(7L))], [
        f.k2.from(@m.lit(0L)),
        f.n.from(@m.lit(n)),
        f.m.from(@m.lit(m)),
      ])
    },
    (x, _) => in_its_turn(cup_pen, place, goes_on(x)),
  )
}

///|
/// Goes through the cups that have none, and does something to each.
fn those_with_none(i : Wash, place? : Int32) -> @m.Step[Wash] {
  let f = cup.f
  @m.each(
    cup,
    within=f.rack,
    of=e => e[i.here],
    where_=(x, _) => x[f.n].less(@m.lit(1L)),
    through=@m.any_order(why="each on its own"),
    (x, _) => {
      in_its_turn(
        cup_pen,
        place,
        @m.always(cup_pen.apply(x.set(f.m, @m.lit(1L)))),
      )
    },
  )
}

///|
test "a new row is met as the rule that makes it leaves it" {
  let f = cup.f
  let told = (n : Int64, goes_on) => {
    told_of_these(i => [sure_of_cup(i, n, goes_on), those_with_none(i)])
  }
  let gets = (n : Int64) => {
    (x : @m.Host[Cup, Wash]) => @m.always(cup_pen.apply(x.set(f.n, @m.lit(n))))
  }
  // It comes into the set only by what is done to it at once.
  inspect(
    told(1L, gets(0L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // It is born into the set, and is out of it at once: the birth is what has to be written otherwise.
  inspect(
    told(0L, gets(1L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // It is never in it.
  inspect(
    told(1L, gets(2L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // What is added to may be more by then, so what it comes to is not told.
  inspect(
    told(2L, x => @m.always(cup_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))),
    content="say which is first: which Cup there are, Cup.n",
  )
  // It may be left as it is born, or not: that is told by another row.
  inspect(
    told(0L, x => {
      @m.when(
        x[f.rack.then(rack.f.most)].less(@m.lit(3L)),
        cup_pen.apply(x.set(f.n, @m.lit(1L))),
      ).otherwise(@m.skip(why="it may have none"))
    }),
    content="say which is first: which Cup there are, Cup.n",
  )
}

///|
test "a new row is met as one that comes after its maker leaves it" {
  let f = cup.f
  let then = (i : Wash, k : Int64, does) => {
    @m.at(
      cup,
      e => {
        @m.by_key(
          [f.rack.matches(e[i.here]), f.k.matches(@m.lit(k))],
          missing=@m.skip(why="there is none"),
        )
      },
      (x : @m.Host[Cup, Wash], _) => {
        cup_pen.in_turn(place=1, @m.always(cup_pen.apply(does(x))))
      },
    )
  }
  let one = (x : @m.Host[Cup, Wash]) => {
    @m.always(cup_pen.apply(x.set(f.n, @m.lit(1L))))
  }
  let born = (m : Int64) => {
    (k, does) => {
      told_of_these(i => {
        [
          sure_of_cup(i, 1L, one, m~, place=0),
          those_with_none(i),
          then(i, k, does),
        ]
      })
    }
  }
  let told = born(0L)
  let gets = (n : Int64) => (x : @m.Host[Cup, Wash]) => x.set(f.n, @m.lit(n))
  inspect(
    told(7L, gets(0L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // Whatever is written into it is written out, and it is never one of those that have none.
  inspect(
    told(7L, gets(2L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // So is what is taken from a column of its own that never changes: it is born with a seven there.
  inspect(
    told(7L, x => x.set(f.n, x[f.k])),
    content="say which is first: which Cup there are, Cup.n",
  )
  // It is about another cup.
  inspect(
    told(8L, gets(0L)),
    content="say which is first: which Cup there are, Cup.n",
  )
  // What it comes to may be anything by then.
  inspect(
    told(7L, x => x.set(f.n, x[f.n] + @m.lit(1L))),
    content="say which is first: which Cup there are, Cup.n",
  )
  inspect(
    told(7L, x => x.set(f.n, x[f.m])),
    content="say which is first: which Cup there are, Cup.n",
  )
  // Here more is asked for than the engine does: it is born with five there, and nobody writes that. How the row looks
  // to somebody whose turn has not come is not worked out.
  inspect(
    born(5L)(7L, x => x.set(f.n, x[f.m])),
    content="say which is first: which Cup there are, Cup.n",
  )
  inspect(
    told(7L, x => x.set(f.n, x[f.rack.then(rack.f.most)])),
    content="say which is first: which Cup there are, Cup.n",
  )
}

///|
/// Whoever finds the row that is made sure of gone makes it again, and then again there is one to be removed. Going
/// through what each may do must come to an end all the same. `places`: of the one that makes another beside it, and of
/// the one that removes it.
fn made_sure_of_and_removed(places : (Int32?, Int32?)) -> String raise {
  let f = cup.f
  let told = told_of_these(i => {
    [
      sure_of_cup(
        i,
        1L,
        x => {
          @m.always(
            cup_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)), more=[
              cup_pen.born(_ => {
                [
                  f.rack.from(x[f.rack]),
                  f.k.from(@m.lit(9L)),
                  f.k2.from(@m.lit(0L)),
                  f.n.from(@m.lit(0L)),
                  f.m.from(@m.lit(0L)),
                ]
              }),
            ]),
          )
        },
        place?=places.0,
      ),
      sure_of_cup(
        i,
        1L,
        x => @m.always(cup_pen.apply(x.remove())),
        place?=places.1,
      ),
    ]
  })
  // It grows with what the two write, and not with how often each could have its turn again.
  told
}

///|
test "what is made sure of by the one and removed by the other is gone through once" {
  for places in [(None, None), (Some(0), None), (None, Some(0))] {
    inspect(
      made_sure_of_and_removed(places),
      content="say which is first: which Cup there are",
    )
  }
  inspect(
    made_sure_of_and_removed((Some(0), Some(1))),
    content="nothing to say",
  )
  inspect(
    made_sure_of_and_removed((Some(1), Some(0))),
    content="nothing to say",
  )
  inspect(
    made_sure_of_and_removed((Some(0), Some(0))),
    content="other places: one row has caused both",
  )
}

///|
struct Fill {
  here : @m.Field[Fill, @m.Id[Rack], @m.Found]
  one : @m.Field[Fill, @m.Id[Cup], @m.Found]
  n : @m.Field[Fill, Int64, @m.Told]
}

///|
/// Two rules go through the new cups: the one does something to those with fewer than two, the other to the rest. What
/// is told of the two, at one place, where a third before them makes a cup with this in it.
fn new_ones_told_apart(
  n : (Fill, @m.Event[Cup, Fill]) -> @m.Expr[Cup, Fill, Int64],
  where_~ : (@m.Raw[Cup, Fill], @m.Event[Cup, Fill]) -> @m.Expr[Cup, Fill, Bool] = (
    _,
    _,
  ) => @m.lit(true),
  key~ : (Fill, @m.Event[Cup, Fill]) -> @m.Expr[Cup, Fill, Int64] = (_, _) => {
    @m.lit(7L)
  },
) -> String raise {
  let f = cup.f
  let fill : @m.Interaction[Fill, Unit, @m.System] = @m.interaction(
    "Fill",
    who=@m.system,
    outcome=@m.done(),
    i => {
      here: i.arg_row(
        "here",
        rack.name,
        missing=bad,
        on_its_own="for this example",
      ),
      one: i.arg_row(
        "one",
        cup.name,
        missing=bad,
        on_its_own="for this example",
      ),
      n: i.arg("n", @m.int),
    },
  )
  let m = @m.module_("cups", [rack.part(), cup.part(), fill.part()], wires=w => {
    w.when_asked(fill, (i, _) => {
      let goes_through = (few : Bool) => {
        let skip = @m.skip(why="it is for the other")
        @m.each(
          cup,
          within=f.rack,
          of=e => e[i.here],
          where_~,
          through=@m.any_order(why="each on its own"),
          (x, _) => {
            let new_and_few = x.newborn() & x[f.n].less(@m.lit(2L))
            cup_pen.in_turn(
              place=1,
              if few {
                @m.when(new_and_few, cup_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
                  skip,
                )
              } else {
                @m.when(new_and_few, skip)
                .when(x.newborn(), cup_pen.apply(x.set(f.m, @m.lit(2L))))
                .otherwise(skip)
              },
            )
          },
        )
      }
      [
        goes_through(true),
        goes_through(false),
        @m.at(
          cup,
          e => {
            cup_pen.or_born(
              [f.rack.matches(e[i.here]), f.k.matches(key(i, e))],
              [f.k2.from(@m.lit(0L)), f.n.from(n(i, e)), f.m.from(@m.lit(0L))],
            )
          },
          (_, _) => {
            cup_pen.in_turn(place=0, @m.always(@m.skip(why="it is there")))
          },
        ),
      ]
    })
  })
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard Rules::of(program).iter().find_first(r => r.root().contains("Fill"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Fill")
  }
  tells(rules.pair(i, j))
}

///|
test "of a new row only what is written out tells two apart" {
  inspect(
    new_ones_told_apart((_, _) => @m.lit(1L)),
    content="other places: one row has caused both",
  )
  // With another payload it would be the same row, and what is told of it must be the same.
  inspect(
    new_ones_told_apart((i, e) => e[i.n]),
    content="other places: one row has caused both",
  )
  inspect(
    new_ones_told_apart((i, e) => e[i.one.then(cup.f.n)]),
    content="other places: one row has caused both",
  )
  // Such a column never changes.
  inspect(
    new_ones_told_apart((i, e) => e[i.one.then(cup.f.k)]),
    content="other places: one row has caused both",
  )
}

///|
test "a payload that says the number of a row has not written it out" {
  let f = cup.f
  let told = n => {
    new_ones_told_apart(n, key=(i, e) => e[i.n], where_=(x, _) => {
      x[f.k].equals(@m.lit(7L))
    })
  }
  // Only where the payload says 7 do the two go through the new cup, and then it is born with seven as well. By that
  // alone they are told apart.
  inspect(
    told((_, _) => @m.lit(7L)),
    content="other places: one row has caused both",
  )
  inspect(
    told((i, e) => e[i.n]),
    content="other places: one row has caused both",
  )
}

///|
/// The cup 1 stands on a rack with `most` places and has 9. Then the `n` and the `m` of the cups 7 and 8, as far as they are
/// there.
async fn washes(
  name : String,
  expect : String,
  steps : (Wash) -> Array[@m.Step[Wash]],
  most~ : Int64 = 5L,
) -> Unit {
  ends(
    name,
    if expect == "needs an order" {
      expect
    } else {
      "1 9 0, \{expect}"
    },
    washing(steps),
    [("Cup", "\"k\", \"n\", \"m\"")],
    async fn(t) {
      let on = t.seed(rack, [@trial.holds(rack.f.most, most)])
      let one = t.seed(cup, [
        @trial.holds(cup.f.rack, on),
        @trial.holds(cup.f.k, 1L),
        @trial.holds(cup.f.k2, 0L),
        @trial.holds(cup.f.n, 9L),
        @trial.holds(cup.f.m, 0L),
      ])
      ignore(
        t
        .app()
        .dispatch(wash, by=t.door().system("c"), [
          wash.f.one.to(one),
          wash.f.here.to(on),
          wash.f.there.to(on),
        ]),
      )
    },
  )
}

///|
/// What the one that goes through those that have none finds of a new one: it tells each of them a 1.
async test "a new row is found as the rule that has made it has left it" {
  let f = cup.f
  let gets = (n : Int64) => {
    (x : @m.Host[Cup, Wash]) => @m.always(cup_pen.apply(x.set(f.n, @m.lit(n))))
  }
  let one_more = (x : @m.Host[Cup, Wash]) => {
    @m.always(cup_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
  }
  let where_few = (x : @m.Host[Cup, Wash]) => {
    @m.when(
      x[f.rack.then(rack.f.most)].less(@m.lit(3L)),
      cup_pen.apply(x.set(f.n, @m.lit(1L))),
    ).otherwise(@m.skip(why="it may have none"))
  }
  let cases : Array[
    (
      String,
      Int64,
      (@m.Host[Cup, Wash]) -> @m.Cases[Cup, Wash],
      Int64,
      String,
      String,
    ),
  ] = [
    ("it comes to have none", 1L, gets(0L), 5L, "7 0 1", "7 0 0"),
    ("it is born with none and gets one", 0L, gets(1L), 5L, "7 1 0", "7 1 0"),
    ("it never has none", 1L, gets(2L), 5L, "7 2 0", "7 2 0"),
    ("one more", 2L, one_more, 5L, "7 3 0", "7 3 0"),
    ("left as it is born", 0L, where_few, 5L, "7 0 1", "7 0 0"),
    ("and not left so", 0L, where_few, 2L, "7 1 0", "7 1 0"),
  ]
  for one in cases {
    for places in orders {
      washes(one.0, by_order(places, one.4, one.5), most=one.3, i => {
        [
          sure_of_cup(i, one.1, one.2, place?=places.0),
          those_with_none(i, place?=places.1),
        ]
      })
    }
  }
}

///|
/// One makes it and gives it a 1, another that comes after it writes into it, and the third goes through those that have
/// none: last of all, or first.
async test "a new row is found as one that comes after its maker has left it" {
  let f = cup.f
  let cases : Array[
    (
      String,
      Int64,
      Int64,
      (@m.Host[Cup, Wash]) -> @m.Effect[Cup, Wash],
      String,
      String,
    ),
  ] = [
    ("it is given none", 0L, 7L, x => x.set(f.n, @m.lit(0L)), "7 0 1", "7 0 0"),
    ("it is given two", 0L, 7L, x => x.set(f.n, @m.lit(2L)), "7 2 0", "7 2 0"),
    ("its own number", 0L, 7L, x => x.set(f.n, x[f.k]), "7 7 0", "7 7 0"),
    ("another is told", 0L, 8L, x => x.set(f.n, @m.lit(0L)), "7 1 0", "7 1 0"),
    ("one more", 0L, 7L, x => x.set(f.n, x[f.n] + @m.lit(1L)), "7 2 0", "7 2 0"),
    ("what else it has", 0L, 7L, x => x.set(f.n, x[f.m]), "7 0 1", "7 0 0"),
    (
      "what else it has, a five",
      5L,
      7L,
      x => x.set(f.n, x[f.m]),
      "7 5 5",
      "7 5 5",
    ),
    (
      "what its rack has",
      0L,
      7L,
      x => x.set(f.n, x[f.rack.then(rack.f.most)]),
      "7 5 0",
      "7 5 0",
    ),
  ]
  for one in cases {
    for last in ([None, Some(true), Some(false)] : Array[Bool?]) {
      washes(
        one.0,
        match last {
          None => "needs an order"
          Some(true) => one.4
          Some(false) => one.5
        },
        i => {
          [
            sure_of_cup(
              i,
              1L,
              x => @m.always(cup_pen.apply(x.set(f.n, @m.lit(1L)))),
              m=one.1,
              place=1,
            ),
            those_with_none(
              i,
              place?=last.map(last => if last { 3 } else { 0 }),
            ),
            @m.at(
              cup,
              e => {
                @m.by_key(
                  [f.rack.matches(e[i.here]), f.k.matches(@m.lit(one.2))],
                  missing=@m.skip(why="there is none"),
                )
              },
              (x : @m.Host[Cup, Wash], _) => {
                cup_pen.in_turn(place=2, @m.always(cup_pen.apply((one.3)(x))))
              },
            ),
          ]
        },
      )
    }
  }
}
