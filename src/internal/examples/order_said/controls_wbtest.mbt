// Two rules, or one that is done for two causes, each written so that by hand it can be told whether it matters who is
// first. What is let through has to come to the same either way; what is not has a case in which it does not.

///|
fn n(value : Int64) -> @m.Expr[Jar, Hit, Int64] {
  @m.lit(value)
}

///|
/// The way the state of a jar goes, with what is written at once.
fn goes_shut(
  a : All,
  more : Array[(@m.Host[Jar, Hit]) -> @m.Effect[Jar, Hit]],
  place? : Int32,
) -> @m.Step[Hit] {
  on_jar(a, (x, _) => {
    in_its_turn(a.jar_pen, place, @m.always(shut_now(a, x, more)))
  })
}

///|
fn shut_now(
  a : All,
  x : @m.Host[Jar, Hit],
  more : Array[(@m.Host[Jar, Hit]) -> @m.Effect[Jar, Hit]],
) -> @m.Then[Jar, Hit] {
  a.jar_pen.apply(
    x.moves(a.jar.f.state, from=[Open], to=Shut, or_refuse=bad),
    more=more.map(one => one(x)),
  )
}

///|
/// The same, asked beforehand.
fn shuts_if_open(
  a : All,
  why : Int64,
  otherwise : (@m.Host[Jar, Hit]) -> @m.Then[Jar, Hit],
) -> @m.Step[Hit] {
  on_jar(a, (x, _) => {
    @m.when(
      x[a.jar.f.state].among([Open]),
      shut_now(a, x, [x => x.set(a.jar.f.why, n(why))]),
    ).otherwise(otherwise(x))
  })
}

///|
fn why(
  a : All,
  value : Int64,
) -> Array[(@m.Host[Jar, Hit]) -> @m.Effect[Jar, Hit]] {
  [x => x.set(a.jar.f.why, n(value))]
}

///|
/// All bands of which the jar is the left one.
fn bands(
  a : All,
  then : (@m.Host[Band, Hit], @m.Event[Band, Hit]) -> @m.Cases[Band, Hit],
  rows~ : @m.Rows = @m.WithNew,
  if_none? : @m.Refusal,
  where_~ : (@m.Raw[Band, Hit]) -> @m.Expr[Band, Hit, Bool] = _ => @m.lit(true),
) -> @m.Step[Hit] {
  @m.each(
    a.band,
    within=a.band.f.left,
    of=e => e[a.hit.f.jar],
    missing=gone,
    rows~,
    if_none~,
    where_=(x, _) => where_(x),
    then,
  )
}

///|
fn is_in(
  a : All,
  state : St,
) -> (@m.Raw[Band, Hit]) -> @m.Expr[Band, Hit, Bool] {
  x => x[a.band.f.state].among([state])
}

///|
/// As many are taken as there are, and no more: whoever is second finds fewer.
test "a number that is asked for and moved by the same rule" {
  let amount = (a : All, e : @m.Event[Jar, Hit]) => e[a.hit.f.amount]
  // By a total that the rule moves with a row of its own.
  inspect(
    met(a => {
      [
        on_jar(a, (x, e) => {
          @m.when(
            amount(a, e).at_most(x[a.jar.f.sum]),
            a.jar_pen.apply(put(a, x, n(0) - amount(a, e), n(0), Held)),
          ).otherwise(@m.skip(why="not enough"))
        }),
      ]
    }),
    content="1 1: Jar.sum",
  )
  // By a column.
  inspect(
    met(a => {
      [
        on_jar(a, (x, e) => {
          @m.when(
            amount(a, e).at_most(x[a.jar.f.n]),
            a.jar_pen.apply(x.set(a.jar.f.n, x[a.jar.f.n] - amount(a, e))),
          ).otherwise(@m.skip(why="not enough"))
        }),
      ]
    }),
    content="1 1: Jar.n",
  )
  // The new row says what the total is after it.
  let after = (a : All, sign : Int64) => {
    on_jar(a, (x, e) => {
      let by = amount(a, e).times(@m.lit(sign))
      @m.always(a.jar_pen.apply(put(a, x, by, x[a.jar.f.sum] + by, Held)))
    })
  }
  inspect(met(a => [after(a, 1)]), content="1 1: Jar.sum")
  inspect(
    met(a => [after(a, 1), after(a, -1)]),
    content="1 1: Jar.sum | 1 2: Jar.sum | 2 2: Jar.sum",
  )
  // There is one hit only.
  inspect(met(one=true, a => [after(a, 1)]), content="nothing to say")
}

///|
test "a number that is only added to, whoever asks for it" {
  inspect(
    met(a => {
      [
        on_jar(a, (x, e) => {
          @m.always(a.jar_pen.apply(put(a, x, e[a.hit.f.amount], n(0), Held)))
        }),
      ]
    }),
    content="nothing to say",
  )
  inspect(
    met(a => {
      [
        on_jar(a, (x, e) => {
          @m.always(
            a.jar_pen.apply(x.set(a.jar.f.n, x[a.jar.f.n] + e[a.hit.f.amount])),
          )
        }),
      ]
    }),
    content="1 1: Jar.n",
  )
  // Written and not added.
  inspect(
    met(a => {
      [
        on_jar(a, (x, e) => {
          @m.always(a.jar_pen.apply(x.set(a.jar.f.n, e[a.hit.f.amount])))
        }),
      ]
    }),
    content="1 1: Jar.n",
  )
}

///|
/// Two that do the very same: which of them is first nobody can see afterwards.
test "one rule for two hits, where nothing of the hit is in what it does" {
  // As many as there is room for.
  let room = (a : All, by : (@m.Event[Jar, Hit]) -> @m.Expr[Jar, Hit, Int64]) => {
    on_jar(a, (x, e) => {
      @m.when(
        x[a.jar.f.held].less(x[a.jar.f.n]),
        a.jar_pen.apply(put(a, x, by(e), n(0), Held)),
      ).otherwise(a.jar_pen.apply(put(a, x, by(e), n(0), Loose)))
    })
  }
  inspect(met(a => [room(a, _ => n(0))]), content="1 1: Jar.held")
  // Now it can be seen which of them has got it.
  inspect(met(a => [room(a, e => e[a.hit.f.amount])]), content="1 1: Jar.held")
  // One more, up to three.
  inspect(
    met(a => {
      [
        on_jar(a, (x, _) => {
          @m.when(
            x[a.jar.f.n].less(n(3)),
            a.jar_pen.apply(x.set(a.jar.f.n, x[a.jar.f.n] + n(1))),
          ).otherwise(@m.skip(why="full"))
        }),
      ]
    }),
    content="1 1: Jar.n",
  )
  // Two columns change places.
  inspect(
    met(a => {
      [
        on_jar(a, (x, _) => {
          @m.always(
            a.jar_pen.apply(x.set(a.jar.f.n, x[a.jar.f.m]), more=[
              x.set(a.jar.f.m, x[a.jar.f.n]),
            ]),
          )
        }),
      ]
    }),
    content="1 1: Jar.n, Jar.m",
  )
}

///|
/// Neither sees what the other does, for both go by what there was before.
test "two rules that each write what the other goes by" {
  inspect(
    met(a => {
      [
        on_jar(a, (x, _) => {
          @m.always(a.jar_pen.apply(x.set(a.jar.f.n, x[a.jar.f.m])))
        }),
        on_jar(a, (x, _) => {
          @m.always(a.jar_pen.apply(x.set(a.jar.f.m, x[a.jar.f.n])))
        }),
      ]
    }),
    content="1 1: Jar.n | 1 2: Jar.n, Jar.m | 2 2: Jar.m",
  )
}

///|
test "two rules that bring a row into one state" {
  let skips = (_ : @m.Host[Jar, Hit]) => @m.skip(why="shut already")
  inspect(
    met(a => [goes_shut(a, why(a, 1)), goes_shut(a, why(a, 2))]),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  inspect(
    met(a => [goes_shut(a, why(a, 1)), goes_shut(a, why(a, 1))]),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  // Whether it is open is asked beforehand by both, or by one.
  inspect(
    met(a => [shuts_if_open(a, 1, skips), shuts_if_open(a, 1, skips)]),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  inspect(
    met(a => [shuts_if_open(a, 1, skips), goes_shut(a, why(a, 1))]),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  inspect(
    met(a => [shuts_if_open(a, 1, skips), shuts_if_open(a, 2, skips)]),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  // Whoever is second does something else.
  inspect(
    met(a => {
      [
        shuts_if_open(a, 1, x => a.jar_pen.apply(x.set(a.jar.f.n, n(7)))),
        goes_shut(a, why(a, 1)),
      ]
    }),
    content="1 1: Jar.state, Jar.why, Jar.n | 1 2: Jar.state, Jar.why | 2 2: Jar.state, Jar.why",
  )
  // What each writes with it is another column.
  inspect(
    met(a => {
      [shuts_if_open(a, 1, skips), goes_shut(a, [x => x.set(a.jar.f.n, n(1))])]
    }),
    content="1 1: Jar.state, Jar.why | 1 2: Jar.state | 2 2: Jar.state, Jar.n",
  )
  // Each makes a row with it, of the same number or another.
  let and_one = (a : All, by : Int64) => {
    goes_shut(a, [x => put(a, x, n(by), n(0), Held)])
  }
  inspect(
    met(one=true, a => [and_one(a, 1), and_one(a, 2)]),
    content="1 2: Jar.state",
  )
  inspect(
    met(one=true, a => [and_one(a, 1), and_one(a, 1)]),
    content="1 2: Jar.state",
  )
}

///|
test "a switch" {
  let on = (a : All, otherwise : (@m.Host[Jar, Hit]) -> @m.Then[Jar, Hit]) => {
    on_jar(a, (x, _) => {
      @m.when(
        x[a.jar.f.n].equals(n(0)),
        a.jar_pen.apply(x.set(a.jar.f.n, n(1))),
      ).otherwise(otherwise(x))
    })
  }
  let turns = (a : All) => on(a, x => a.jar_pen.apply(x.set(a.jar.f.n, n(0))))
  inspect(met(a => [turns(a)]), content="1 1: Jar.n")
  inspect(
    met(a => [on(a, _ => @m.skip(why="it is on")), turns(a)]),
    content="1 1: Jar.n | 1 2: Jar.n | 2 2: Jar.n",
  )
}

///|
/// In the one state it writes this, in the other that. They keep out of each other's way as long as nobody before them
/// may move the state.
test "two rules for two states" {
  let writes = (a : All, state : St, value : Int64, place : Int32?) => {
    on_jar(a, (x, _) => {
      in_its_turn(
        a.jar_pen,
        place,
        @m.when(
          x[a.jar.f.state].among([state]),
          a.jar_pen.apply(x.set(a.jar.f.m, n(value))),
        ).otherwise(@m.skip(why="it is not")),
      )
    })
  }
  inspect(
    met(one=true, a => [writes(a, Shut, 2, None), writes(a, Open, 1, None)]),
    content="1 2: Jar.m",
  )
  inspect(
    met(one=true, a => {
      [
        goes_shut(a, [], place=0),
        writes(a, Shut, 2, Some(1)),
        writes(a, Open, 1, None),
      ]
    }),
    content="1 3: Jar.state | 2 3: Jar.m",
  )
}

///|
/// A band is on the left one of its jars and on the right one: the same band may be reached from both sides.
test "two rules that come to one row from two sides" {
  let from = (a : All, left : Bool, why : Int64) => {
    let p = a.band.f
    @m.each(
      a.band,
      within=if left { p.left } else { p.right },
      of=e => e[a.hit.f.jar],
      missing=gone,
      where_=(x, _) => x[p.state].among([Open]),
      (x, _) => {
        @m.always(
          a.band_pen.apply(
            x.moves(p.state, from=[Open], to=Shut, or_refuse=bad),
            more=[x.set(p.why, @m.lit(why))],
          ),
        )
      },
    )
  }
  let both = (a : All) => [from(a, true, 1), from(a, false, 2)]
  // Two jars are hit, one at each end.
  inspect(
    met(apart=true, both),
    content="1 1: Band.state, Band.why | 1 2: Band.state, Band.why | 2 2: Band.state, Band.why",
  )
  // One is, and a band may have both its ends there, or may not.
  inspect(met(one=true, both), content="1 2: Band.state, Band.why")
  inspect(met(apart=true, one=true, both), content="1 2: Band.state, Band.why")
}

///|
test "one rule for two hits, about all rows of a set" {
  let f = (a : All) => a.band.f.why
  let up = (
    a : All,
    asked_in_arm : Bool,
    by : (@m.Event[Band, Hit]) -> @m.Expr[Band, Hit, Int64],
  ) => {
    let few = (x : @m.Expr[Band, Hit, Int64]) => x.less(@m.lit(3L))
    bands(
      a,
      where_=x => if asked_in_arm { @m.lit(true) } else { few(x[f(a)]) },
      (x, e) => {
        let more = a.band_pen.apply(x.set(f(a), x[f(a)] + by(e)))
        if asked_in_arm {
          @m.when(few(x[f(a)]), more).otherwise(@m.skip(why="full"))
        } else {
          @m.always(more)
        }
      },
    )
  }
  // One more, up to three, asked in the arm or where the rows are chosen.
  inspect(met(a => [up(a, true, _ => @m.lit(1L))]), content="1 1: Band.why")
  inspect(met(a => [up(a, false, _ => @m.lit(1L))]), content="1 1: Band.why")
  // As many more as the hit says.
  inspect(
    met(a => [up(a, true, e => e[a.hit.f.amount])]),
    content="1 1: Band.why",
  )
  inspect(
    met(a => [up(a, false, e => e[a.hit.f.amount])]),
    content="1 1: Band.why",
  )
}

///|
test "a new row, and a rule about all rows of the set it is of" {
  let born = (a : All) => {
    on_jar(a, (x, _) => {
      @m.always(
        a.band_pen.births(_ => {
          [
            a.band.f.left.from(x.id()),
            a.band.f.right.from(x.id()),
            a.band.f.why.from(@m.lit(0L)),
            a.band.f.state.born(Open),
          ]
        }),
      )
    })
  }
  let up = (a : All, x : @m.Host[Band, Hit]) => {
    a.band_pen.apply(x.set(a.band.f.why, x[a.band.f.why] + @m.lit(1L)))
  }
  let all = (a : All, rows : @m.Rows, state : St) => {
    bands(a, rows~, where_=is_in(a, state), (x, _) => @m.always(up(a, x)))
  }
  inspect(
    met(one=true, a => [born(a), all(a, WithNew, Open)]),
    content="1 2: which Band there are",
  )
  inspect(
    met(one=true, a => [born(a), all(a, OnlyOld, Open)]),
    content="nothing to say",
  )
  // It is not born in that state.
  inspect(
    met(one=true, a => [born(a), all(a, WithNew, Shut)]),
    content="1 2: which Band there are",
  )
  // The same, asked in the arm.
  let arm = (a : All, state : St) => {
    bands(a, (x, _) => {
      @m.when(x[a.band.f.state].among([state]), up(a, x)).otherwise(
        @m.skip(why="it is not"),
      )
    })
  }
  inspect(
    met(one=true, a => [born(a), arm(a, Open)]),
    content="1 2: which Band there are",
  )
  inspect(
    met(one=true, a => [born(a), arm(a, Shut)]),
    content="1 2: which Band there are",
  )
  // Only the first of all is looked at, and the new one may be that.
  inspect(
    met(one=true, a => {
      let p = a.band.f
      [
        born(a),
        @m.each(
          a.band,
          within=p.left,
          of=e => e[a.hit.f.jar],
          missing=gone,
          rows=WithNew,
          through=@m.only_first(1, by=p.why.rising()),
          where_=(_, _) => @m.lit(true),
          (x, _) => {
            @m.when(
              x[p.state].among([Shut]),
              a.band_pen.apply(x.set(p.why, @m.lit(5L))),
            ).otherwise(@m.skip(why="it is not"))
          },
        ),
      ]
    }),
    content="1 2: which Band there are",
  )
}

///|
test "two rules that go through one set" {
  let shut = (x : @m.Host[Band, Hit], a : All) => {
    @m.always(
      a.band_pen.apply(
        x.moves(a.band.f.state, from=[Open], to=Shut, or_refuse=bad),
      ),
    )
  }
  let all = (a : All, must : Bool) => {
    bands(
      a,
      rows=OnlyOld,
      if_none?=if must { Some(bad) } else { None },
      where_=is_in(a, Open),
      (x, _) => shut(x, a),
    )
  }
  let first = (a : All) => {
    @m.each(
      a.band,
      within=a.band.f.left,
      of=e => e[a.hit.f.jar],
      missing=gone,
      rows=OnlyOld,
      through=@m.only_first(1, by=a.band.f.why.rising()),
      where_=(x, _) => x[a.band.f.state].among([Open]),
      (x, _) => shut(x, a),
    )
  }
  inspect(
    met(one=true, a => [all(a, false), all(a, false)]),
    content="1 2: Band.state",
  )
  // The first of those that are open is another one afterwards.
  inspect(
    met(one=true, a => [all(a, false), first(a)]),
    content="1 2: Band.state",
  )
  inspect(met(a => [first(a)]), content="1 1: Band.state")
  // Whoever is second finds none, and refuses.
  inspect(
    met(one=true, a => [all(a, false), all(a, true)]),
    content="1 2: Band.state",
  )
  let removes = (a : All, must : Bool) => {
    bands(a, rows=OnlyOld, if_none?=if must { Some(bad) } else { None }, (x, _) => {
      @m.always(a.band_pen.apply(x.remove()))
    })
  }
  inspect(
    met(one=true, a => [removes(a, false), removes(a, false)]),
    content="1 2: which Band there are",
  )
  inspect(
    met(one=true, a => [removes(a, false), removes(a, true)]),
    content="1 2: which Band there are",
  )
  // The other makes sure that there is one, and does nothing more.
  let sure = (a : All) => {
    @m.at(
      a.band,
      e => {
        a.band_pen.or_born(
          [
            a.band.f.left.matches(e[a.hit.f.jar]),
            a.band.f.right.matches(e[a.hit.f.jar]),
          ],
          [a.band.f.why.from(@m.lit(0L)), a.band.f.state.born(Open)],
        )
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    )
  }
  inspect(
    met(one=true, a => [removes(a, false), sure(a)]),
    content="1 2: which Band there are",
  )
}
