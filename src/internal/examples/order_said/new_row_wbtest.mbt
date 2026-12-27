// A rule that makes sure of a row goes on with it in the same turn. Whoever has nothing said of itself and that rule
// is taken to see the row as it is born, or as that turn has left it.

///|
/// What is told of the first two of these rules.
fn told_of_these(steps : (Wash) -> Array[@m.Step[Wash]]) -> String raise {
  told_and_looked(steps).0
}

///|
/// The same, and how much was looked at for it.
fn told_and_looked(
  steps : (Wash) -> Array[@m.Step[Wash]],
) -> (String, Int64) raise {
  let wash : @m.Interaction[Wash, Unit, @m.System] = @m.interaction(
    "Wash",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_row("one", cup.name, missing=bad),
      here: i.arg_row("here", rack.name, missing=bad),
      there: i.arg_row("there", rack.name, missing=bad),
    },
    does=(i, _) => steps(i),
  )
  let m = @m.module_("cups", [rack.part(), cup.part(), wash.part()])
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard @meet.Rules::of(program)
    .iter()
    .find_first(r => r.root().contains("Wash"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Wash")
  }
  (tells(rules.pair(i, j)), rules.looked())
}

///|
/// Makes sure that there is a cup 7, born with this `n`, and goes on with it.
fn sure_of_cup(
  i : Wash,
  n : Int64,
  goes_on : (@m.Host[Cup, Wash]) -> @m.Cases[Cup, Wash],
  m~ : Int64 = 0,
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
    (x, _) => goes_on(x),
  )
}

///|
/// Goes through the cups that have none, and does something to each.
fn those_with_none(i : Wash) -> @m.Step[Wash] {
  let f = cup.f
  @m.each(
    cup,
    within=f.rack,
    of=e => e[i.here],
    where_=(x, _) => x[f.n].less(@m.lit(1L)),
    any_order="each on its own",
    (x, _) => @m.always(cup_pen.apply(x.set(f.m, @m.lit(1L)))),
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
  inspect(told(1L, gets(0L)), content="say which is first")
  // It is born into the set, and is out of it at once: the birth is what has to be written otherwise.
  inspect(told(0L, gets(1L)), content="let it be born with its last Cup.n")
  // It is never in it.
  inspect(told(1L, gets(2L)), content="nothing to say")
  // What is added to may be more by then, so what it comes to is not told.
  inspect(
    told(2L, x => @m.always(cup_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))),
    content="say which is first",
  )
  // It may be left as it is born, or not: that is told by another row.
  inspect(
    told(0L, x => {
      @m.when(
        x[f.rack.then(rack.f.most)].less(@m.lit(3L)),
        cup_pen.apply(x.set(f.n, @m.lit(1L))),
      ).otherwise(@m.skip(why="it may have none"))
    }),
    content="say which is first",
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
      (x : @m.Host[Cup, Wash], _) => @m.always(cup_pen.apply(does(x))),
    )
  }
  let one = (x : @m.Host[Cup, Wash]) => {
    @m.always(cup_pen.apply(x.set(f.n, @m.lit(1L))))
  }
  let turn = (step : @m.Step[Wash], place : Int32) => {
    step.in_turn(place~, by=(_ : @m.Event[Cup, Wash]) => [])
  }
  let born = (m : Int64) => {
    (k, does) => {
      told_of_these(i => {
        [
          turn(sure_of_cup(i, 1L, one, m~), 0),
          those_with_none(i),
          turn(then(i, k, does), 1),
        ]
      })
    }
  }
  let told = born(0L)
  let gets = (n : Int64) => (x : @m.Host[Cup, Wash]) => x.set(f.n, @m.lit(n))
  inspect(told(7L, gets(0L)), content="say which is first")
  // Whatever is written into it is written out, and it is never one of those that have none.
  inspect(told(7L, gets(2L)), content="nothing to say")
  // So is what is taken from a column of its own that never changes: it is born with a seven there.
  inspect(told(7L, x => x.set(f.n, x[f.k])), content="nothing to say")
  // It is about another cup.
  inspect(told(8L, gets(0L)), content="nothing to say")
  // What it comes to may be anything by then.
  inspect(
    told(7L, x => x.set(f.n, x[f.n] + @m.lit(1L))),
    content="say which is first",
  )
  inspect(told(7L, x => x.set(f.n, x[f.m])), content="say which is first")
  // Here more is asked for than the engine does: it is born with five there, and nobody writes that. How the row looks
  // to somebody whose turn has not come is not worked out.
  inspect(born(5L)(7L, x => x.set(f.n, x[f.m])), content="say which is first")
  inspect(
    told(7L, x => x.set(f.n, x[f.rack.then(rack.f.most)])),
    content="say which is first",
  )
}

///|
/// Whoever finds the row that is made sure of gone makes it again, and then again there is one to be removed. Going
/// through what each may do must come to an end all the same. `places`: of the one that makes another beside it, and of
/// the one that removes it.
fn made_sure_of_and_removed(places : (Int32?, Int32?)) -> String raise {
  let f = cup.f
  let turn = (step : @m.Step[Wash], place : Int32?) => {
    match place {
      Some(place) => step.in_turn(place~, by=(_ : @m.Event[Cup, Wash]) => [])
      None => step
    }
  }
  let (told, looked) = told_and_looked(i => {
    [
      turn(
        sure_of_cup(i, 1L, x => {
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
        }),
        places.0,
      ),
      turn(
        sure_of_cup(i, 1L, x => @m.always(cup_pen.apply(x.remove()))),
        places.1,
      ),
    ]
  })
  // It grows with what the two write, and not with how often each could have its turn again.
  assert_true(looked < 2000L)
  told
}

///|
test "what is made sure of by the one and removed by the other is gone through once" {
  for places in [(None, None), (Some(0), None), (None, Some(0))] {
    inspect(made_sure_of_and_removed(places), content="say which is first")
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
      here: i.arg_row("here", rack.name, missing=bad),
      one: i.arg_row("one", cup.name, missing=bad),
      n: i.arg("n", @m.int),
    },
    does=(i, _) => {
      let goes_through = (few : Bool) => {
        let skip = @m.skip(why="it is for the other")
        @m.each(
          cup,
          within=f.rack,
          of=e => e[i.here],
          where_~,
          any_order="each on its own",
          (x, _) => {
            let new_and_few = x.newborn() & x[f.n].less(@m.lit(2L))
            if few {
              @m.when(new_and_few, cup_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
                skip,
              )
            } else {
              @m.when(new_and_few, skip)
              .when(x.newborn(), cup_pen.apply(x.set(f.m, @m.lit(2L))))
              .otherwise(skip)
            }
          },
        )
      }
      let turn = (step : @m.Step[Fill], place : Int32) => {
        step.in_turn(place~, by=(_ : @m.Event[Cup, Fill]) => [])
      }
      [
        turn(goes_through(true), 1),
        turn(goes_through(false), 1),
        turn(
          @m.at(
            cup,
            e => {
              cup_pen.or_born(
                [f.rack.matches(e[i.here]), f.k.matches(key(i, e))],
                [f.k2.from(@m.lit(0L)), f.n.from(n(i, e)), f.m.from(@m.lit(0L))],
              )
            },
            (_, _) => @m.always(@m.skip(why="it is there")),
          ),
          0,
        ),
      ]
    },
  )
  let m = @m.module_("cups", [rack.part(), cup.part(), fill.part()])
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard @meet.Rules::of(program)
    .iter()
    .find_first(r => r.root().contains("Fill"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Fill")
  }
  tells(rules.pair(i, j))
}

///|
test "of a new row only what is written out tells two apart" {
  inspect(new_ones_told_apart((_, _) => @m.lit(1L)), content="nothing to say")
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
    content="nothing to say",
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
  inspect(told((_, _) => @m.lit(7L)), content="nothing to say")
  inspect(
    told((i, e) => e[i.n]),
    content="other places: one row has caused both",
  )
}
