// Two rules that take the row with one key, or make it where there is none, and nothing says which of
// them is first.

///|
/// By a key that always holds. `starts`: what a new one is given; then the arms.
fn sure_of(
  a : All,
  starts : (@m.Event[Band, Hit]) -> @m.Expr[Band, Hit, Int64],
  arms : (@m.Host[Band, Hit], @m.Event[Band, Hit]) -> @m.Cases[Band, Hit],
) -> @m.Step[Hit] {
  @m.at(
    a.band,
    e => {
      a.band_pen.or_born(
        [
          a.band.f.left.matches(e[a.hit.f.jar]),
          a.band.f.right.matches(e[a.hit.f.jar]),
        ],
        [a.band.f.why.from(starts(e)), a.band.f.state.born(Open)],
      )
    },
    arms,
  )
}

///|
/// By a key that holds only while the row is held. Where there is none, one is made and nothing more is
/// done to it.
fn sure_while_held(
  a : All,
  starts : Int64,
  arms : (@m.Host[Cork, Hit]) -> @m.Cases[Cork, Hit],
  born~ : St = Held,
) -> @m.Step[Hit] {
  @m.at(
    a.cork,
    e => {
      @m.by_key_while(
        [a.cork.f.jar.matches(e[a.hit.f.jar])],
        a.cork.f.state.in_([Held]),
        missing=a.cork_pen.births(_ => {
          [
            a.cork.f.jar.from(e[a.hit.f.jar]),
            a.cork.f.why.from(@m.lit(starts)),
            a.cork.f.state.born(born),
          ]
        }),
      )
    },
    (x, _) => arms(x),
  )
}

///|
fn judged_two(steps : (All) -> Array[@m.Step[Hit]]) -> String raise {
  let rules = laid_out(steps)
  let all = of_hit(rules)
  tells(rules.pair(all[0], all[all.length() - 1]))
}

///|
test "two that make sure of one row, and a new one is not given the same by both" {
  let n = (k : Int64) => (_ : @m.Event[Band, Hit]) => @m.lit(k)
  let nothing = (_ : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
    @m.always(@m.skip(why="there is one"))
  }
  let sets = (a : All, k : Int64) => {
    (x : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
      @m.always(a.band_pen.apply(x.set(a.band.f.why, @m.lit(k))))
    }
  }
  let sets_new = (a : All, k : Int64) => {
    (x : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
      @m.when(x.newborn(), a.band_pen.apply(x.set(a.band.f.why, @m.lit(k)))).otherwise(
        @m.skip(why="it was there"),
      )
    }
  }
  // It is born with one number or with another.
  inspect(
    judged_two(a => [sure_of(a, n(0L), nothing), sure_of(a, n(1L), nothing)]),
    content="say which is first: which Band there are",
  )
  // By one rule, but the number is told by what has caused it.
  inspect(
    judged_two(a => [sure_of(a, e => e[a.hit.f.amount], nothing)]),
    content="say which is first: which Band there are",
  )
  // It is born alike, and then the arms write one number or another.
  inspect(
    judged_two(a => {
      [sure_of(a, n(0L), sets(a, 1L)), sure_of(a, n(0L), sets(a, 2L))]
    }),
    content="say which is first: which Band there are, Band.why",
  )
  // One of them writes only where the row is new.
  inspect(
    judged_two(a => {
      [sure_of(a, n(0L), sets_new(a, 1L)), sure_of(a, n(0L), sets(a, 2L))]
    }),
    content="say which is first: which Band there are, Band.why",
  )
  inspect(
    judged_two(a => {
      [sure_of(a, n(0L), sets_new(a, 1L)), sure_of(a, n(0L), sets_new(a, 2L))]
    }),
    content="say which is first: which Band there are, Band.why",
  )
  // Whoever is first, it comes to the same: nothing has to be said.
  inspect(
    judged_two(a => [sure_of(a, n(0L), nothing), sure_of(a, n(0L), nothing)]),
    content="say which is first: which Band there are",
  )
  inspect(
    judged_two(a => {
      [sure_of(a, n(0L), sets(a, 1L)), sure_of(a, n(0L), sets(a, 1L))]
    }),
    content="say which is first: which Band there are, Band.why",
  )
  // `newborn` says that this dispatch has made the row, and not that this rule has. So the one that asks for it
  // writes its number whichever of the two has made it. If it said that this rule has, an order would be
  // needed here.
  inspect(
    judged_two(a => {
      [sure_of(a, n(0L), sets_new(a, 1L)), sure_of(a, n(0L), nothing)]
    }),
    content="say which is first: which Band there are",
  )
}

///|
test "two that make sure of one row by a key that holds only in some states" {
  let nothing = (_ : @m.Host[Cork, Hit]) => {
    @m.always(@m.skip(why="there is one"))
  }
  let sets = (a : All, k : Int64) => {
    (x : @m.Host[Cork, Hit]) => {
      @m.always(a.cork_pen.apply(x.set(a.cork.f.why, @m.lit(k))))
    }
  }
  let sets_new = (a : All, k : Int64) => {
    (x : @m.Host[Cork, Hit]) => {
      @m.when(x.newborn(), a.cork_pen.apply(x.set(a.cork.f.why, @m.lit(k)))).otherwise(
        @m.skip(why="it was there"),
      )
    }
  }
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, nothing), sure_while_held(a, 1L, nothing)]
    }),
    content="say which is first: which Cork there are",
  )
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, sets(a, 1L)), sure_while_held(a, 0L, sets(a, 2L))]
    }),
    content="say which is first: which Cork there are, Cork.why",
  )
  inspect(
    judged_two(a => {
      [
        sure_while_held(a, 0L, sets_new(a, 1L)),
        sure_while_held(a, 0L, sets(a, 2L)),
      ]
    }),
    content="say which is first: which Cork there are, Cork.why",
  )
  // Whoever is second finds the row and does its own, and the first has done nothing to it.
  let adds = (a : All) => {
    (x : @m.Host[Cork, Hit]) => {
      @m.always(
        a.cork_pen.apply(x.set(a.cork.f.why, x[a.cork.f.why] + @m.lit(1L))),
      )
    }
  }
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, adds(a)), sure_while_held(a, 0L, nothing)]
    }),
    content="say which is first: which Cork there are",
  )
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, sets_new(a, 1L)), sure_while_held(a, 0L, nothing)]
    }),
    content="say which is first: which Cork there are",
  )
  // One gives the key up. If it is first, the other makes a new row.
  let ends = (a : All) => {
    (x : @m.Host[Cork, Hit]) => {
      @m.always(
        a.cork_pen.apply(
          x.moves(a.cork.f.state, from=[Held], to=Loose, or_refuse=bad),
        ),
      )
    }
  }
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, ends(a)), sure_while_held(a, 0L, adds(a))]
    }),
    content="say which is first: which Cork there are, Cork.state",
  )
  // The same where the row that gives it up is found otherwise, and nothing is known of its state.
  inspect(
    judged_two(a => {
      [
        @m.each(
          a.cork,
          within=a.cork.f.jar,
          of=e => e[a.hit.f.jar],
          where_=(_, _) => @m.lit(true),
          rows=@m.OnlyOld,
          (x, _) => ends(a)(x),
        ),
        sure_while_held(a, 0L, nothing),
      ]
    }),
    content="say which is first: Cork.state",
  )
  // The same rule for two causes, and two that say the same: the second finds what the first has made.
  inspect(
    judged_two(a => [sure_while_held(a, 0L, sets(a, 1L))]),
    content="say which is first: which Cork there are, Cork.why",
  )
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, adds(a)), sure_while_held(a, 0L, adds(a))]
    }),
    content="say which is first: which Cork there are, Cork.why",
  )
  inspect(
    judged_two(a => {
      [sure_while_held(a, 0L, nothing), sure_while_held(a, 0L, nothing)]
    }),
    content="say which is first: which Cork there are",
  )
  // One that is born declined has not the key: each makes one of its own.
  inspect(
    judged_two(a => {
      [
        sure_while_held(a, 0L, nothing, born=Loose),
        sure_while_held(a, 1L, nothing, born=Loose),
      ]
    }),
    content="say which is first: which Cork there are",
  )
}

///|
/// The same as `sure_of`, written the other way: nothing more is done to the new one.
fn looked_for(
  a : All,
  starts : Int64,
  arms : (@m.Host[Band, Hit], @m.Event[Band, Hit]) -> @m.Cases[Band, Hit],
) -> @m.Step[Hit] {
  @m.at(
    a.band,
    e => {
      @m.by_key(
        [
          a.band.f.left.matches(e[a.hit.f.jar]),
          a.band.f.right.matches(e[a.hit.f.jar]),
        ],
        missing=a.band_pen.births(_ => {
          [
            a.band.f.state.born(Open),
            a.band.f.left.from(e[a.hit.f.jar]),
            a.band.f.right.from(e[a.hit.f.jar]),
            a.band.f.why.from(@m.lit(starts)),
          ]
        }),
      )
    },
    arms,
  )
}

///|
test "two that make sure of one row and do nothing more to the one they make" {
  let nothing = (_ : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
    @m.always(@m.skip(why="there is one"))
  }
  let adds = (a : All, by : (@m.Event[Band, Hit]) -> @m.Expr[Band, Hit, Int64]) => {
    (x : @m.Host[Band, Hit], e : @m.Event[Band, Hit]) => {
      @m.always(a.band_pen.apply(x.set(a.band.f.why, x[a.band.f.why] + by(e))))
    }
  }
  let one = (_ : @m.Event[Band, Hit]) => @m.lit(1L)
  // Whoever is second adds 1 to the row that the other has made, or neither does anything.
  inspect(
    judged_two(a => {
      [looked_for(a, 0L, adds(a, one)), looked_for(a, 0L, adds(a, one))]
    }),
    content="say which is first: which Band there are, Band.why",
  )
  inspect(
    judged_two(a => [looked_for(a, 0L, nothing), looked_for(a, 0L, nothing)]),
    content="say which is first: which Band there are",
  )
  // Whoever is second adds what its own cause tells.
  inspect(
    judged_two(a => [looked_for(a, 0L, adds(a, e => e[a.hit.f.amount]))]),
    content="say which is first: which Band there are, Band.why",
  )
  // 1 or 0.
  inspect(
    judged_two(a => {
      [looked_for(a, 0L, adds(a, one)), looked_for(a, 0L, nothing)]
    }),
    content="say which is first: which Band there are",
  )
}

///|
test "two that make sure of one row, each written in its own way" {
  let zero = (_ : @m.Event[Band, Hit]) => @m.lit(0L)
  let nothing = (_ : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
    @m.always(@m.skip(why="there is one"))
  }
  let adds = (a : All) => {
    (x : @m.Host[Band, Hit], _ : @m.Event[Band, Hit]) => {
      @m.always(
        a.band_pen.apply(x.set(a.band.f.why, x[a.band.f.why] + @m.lit(1L))),
      )
    }
  }
  inspect(
    judged_two(a => [sure_of(a, zero, nothing), looked_for(a, 0L, nothing)]),
    content="say which is first: which Band there are",
  )
  inspect(
    judged_two(a => [sure_of(a, zero, nothing), looked_for(a, 1L, nothing)]),
    content="say which is first: which Band there are",
  )
  // The new one has 1 whoever is first.
  inspect(
    judged_two(a => [sure_of(a, zero, adds(a)), looked_for(a, 0L, nothing)]),
    content="say which is first: which Band there are",
  )
  // 0 or 1.
  inspect(
    judged_two(a => [sure_of(a, zero, nothing), looked_for(a, 0L, adds(a))]),
    content="say which is first: which Band there are",
  )
  // 2 or 1, though both do the same to a row that they find.
  inspect(
    judged_two(a => [sure_of(a, zero, adds(a)), looked_for(a, 0L, adds(a))]),
    content="say which is first: which Band there are, Band.why",
  )
}
