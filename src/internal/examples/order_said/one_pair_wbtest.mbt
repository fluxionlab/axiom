// One pair of rules, judged by itself: no application is opened, nothing is dispatched, no store is there.

///|
fn laid_out(
  steps : (All) -> Array[@m.Step[Hit]],
  most? : Int32,
) -> @meet.Rules raise {
  let m = build(steps)
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  let all = match most {
    Some(most) => @meet.Rules::of(program, most~)
    None => @meet.Rules::of(program)
  }
  guard all.iter().find_first(r => r.root().contains("Go")) is Some(rules) else {
    fail("no rules of Go")
  }
  rules
}

///|
/// The rules that a row of `Hit` causes, which the decision hands over.
fn of_hit(rules : @meet.Rules) -> Array[Int32] {
  rules.layers().iter().find_first(l => l is [_, ..]).unwrap_or([])
}

///|
fn tells(found : @meet.Meeting?) -> String {
  match found {
    None => "nothing to say"
    Some({ why: Meet | Handed | Rows, .. }) => "say which is first"
    Some({ why: Birth(columns), .. }) =>
      "let it be born with its last \{columns}"
    Some({ why: Tie, .. }) => "they may be alike"
    Some({ why: Level(why), .. }) =>
      match why {
        OneGoesByMore => "other places: one goes by more"
        OneIsTurned => "other places: one goes up and the other down"
        OtherKinds => "other places: they go by things of other kinds"
        OneCause => "other places: one row has caused both"
      }
    Some({ why: Against(_), .. }) => "no order at all"
    Some({ why: TooMany, .. }) => "not known"
    Some({ why: Strange(what), .. }) => "strange: \{what}"
  }
}

///|
/// The account's one number becomes this, where the account stands so.
/// `by`: what it goes by among those of the first place, where its turn is said.
fn becomes(
  a : All,
  n : Int64,
  where_ : St?,
  by? : (@m.Event[Jar, Hit]) -> Array[@m.InTurn[Jar, Hit]],
) -> @m.Step[Hit] {
  @m.at(a.jar, e => @m.by_id(e[a.hit.f.jar]), (x, e) => {
    let then = a.jar_pen.apply(x.set(a.jar.f.n, @m.lit(n)))
    let cases = match where_ {
      Some(st) =>
        @m.when(x[a.jar.f.state].among([st]), then).otherwise(
          @m.skip(why="not so"),
        )
      None => @m.always(then)
    }
    match by {
      Some(by) => a.jar_pen.in_turn(place=0, by=by(e), cases)
      None => cases
    }
  })
}

///|
/// The pair of accounts, or a new one.
fn makes_sure(a : All, n : Int64, place : Int32) -> @m.Step[Hit] {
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
    (x, _) => {
      a.band_pen.in_turn(
        place~,
        @m.always(a.band_pen.apply(x.set(a.band.f.why, @m.lit(n)))),
      )
    },
  )
}

///|
test "one pair by itself" {
  // Two that write different numbers, and two of which only one is ever done.
  let rules = laid_out(a => {
    [
      becomes(a, 1L, None),
      becomes(a, 2L, None),
      becomes(a, 3L, Some(Open)),
      becomes(a, 4L, Some(Shut)),
    ]
  })
  let all = of_hit(rules)
  assert_eq(all.length(), 4)
  inspect(tells(rules.pair(all[0], all[1])), content="say which is first")
  inspect(tells(rules.pair(all[2], all[3])), content="nothing to say")
  inspect(tells(rules.pair(all[0], all[0])), content="nothing to say")
  inspect(tells(rules.pair(all[0], all[2])), content="say which is first")
}

///|
test "a pair with more cases than are looked at is not let through, and it is said why" {
  let steps = (a : All) => {
    [becomes(a, 3L, Some(Open)), becomes(a, 4L, Some(Shut))]
  }
  let pair = (rules : @meet.Rules) => {
    let all = of_hit(rules)
    rules.pair(all[0], all[1])
  }
  inspect(tells(pair(laid_out(steps))), content="nothing to say")
  inspect(tells(pair(laid_out(steps, most=1))), content="not known")
}

///|
test "rules in one place that may each find what the other has made come to an end" {
  let rules = laid_out(a => {
    [makes_sure(a, 1L, 0), makes_sure(a, 2L, 0), makes_sure(a, 3L, 1)]
  })
  let all = of_hit(rules)
  inspect(
    tells(rules.pair(all[0], all[1])),
    content="other places: one row has caused both",
  )
  inspect(tells(rules.pair(all[0], all[0])), content="nothing to say")
  inspect(tells(rules.pair(all[0], all[2])), content="nothing to say")
}

///|
/// What nothing tells apart whatever the rows have is seen from how it is written. One rule that several rows
/// cause is told by their ids, and two that do the same need no order.
test "rules of one place" {
  let by = (
    a : All,
    n : Int64,
    by : (@m.Event[Jar, Hit]) -> Array[@m.InTurn[Jar, Hit]],
  ) => becomes(a, n, None, by~)
  let two = (
    x : (@m.Event[Jar, Hit], Hit) -> Array[@m.InTurn[Jar, Hit]],
    y : (@m.Event[Jar, Hit], Hit) -> Array[@m.InTurn[Jar, Hit]],
    n : Int64,
  ) => {
    let rules = laid_out(a => {
      [by(a, 1L, e => x(e, a.hit.f)), by(a, n, e => y(e, a.hit.f))]
    })
    let all = of_hit(rules)
    tells(rules.pair(all[0], all[1]))
  }
  let least = (e : @m.Event[Jar, Hit], f : Hit) => [e[f.amount].first_least()]
  let more = (e : @m.Event[Jar, Hit], f : Hit) => {
    [e[f.amount].first_least(), e.now().first_least()]
  }
  let greatest = (e : @m.Event[Jar, Hit], f : Hit) => {
    [e[f.amount].first_greatest()]
  }
  let time = (e : @m.Event[Jar, Hit], _ : Hit) => [e.now().first_least()]
  let twice = (e : @m.Event[Jar, Hit], f : Hit) => {
    [(e[f.amount] + e[f.amount]).first_least()]
  }
  for one in [(least, more), (more, least)] {
    inspect(two(one.0, one.1, 2L), content="other places: one goes by more")
  }
  for one in [(least, greatest), (greatest, least)] {
    inspect(
      two(one.0, one.1, 2L),
      content="other places: one goes up and the other down",
    )
  }
  for one in [(least, time), (time, least)] {
    inspect(
      two(one.0, one.1, 2L),
      content="other places: they go by things of other kinds",
    )
  }
  for one in [(least, least), (least, twice), (time, time)] {
    inspect(
      two(one.0, one.1, 2L),
      content="other places: one row has caused both",
    )
  }
  // They do the same: whichever is first, it comes out alike.
  for one in [(least, more), (least, greatest), (least, time), (least, least)] {
    inspect(two(one.0, one.1, 1L), content="nothing to say")
  }
  // One rule, caused by two rows that are handed over together.
  let rules = laid_out(a => {
    [
      @m.at(a.jar, e => @m.by_id(e[a.hit.f.jar]), (x, e) => {
        a.jar_pen.in_turn(
          place=0,
          @m.always(a.jar_pen.apply(x.set(a.jar.f.n, e[a.hit.f.amount]))),
        )
      }),
    ]
  })
  let all = of_hit(rules)
  inspect(tells(rules.pair(all[0], all[0])), content="they may be alike")
}

///|
/// The place is the one way to say which of two is first where one row causes both. What they go by there is for
/// two causes, so it is not looked at, not even where it is written out and never alike: the engine does the same.
test "two of one place that one row has caused are told apart by nothing they go by" {
  let judged = (
    x : (@m.Event[Jar, Hit], Hit) -> @m.Expr[Jar, Hit, Int64],
    y : (@m.Event[Jar, Hit], Hit) -> @m.Expr[Jar, Hit, Int64],
  ) => {
    let rules = laid_out(a => {
      [
        becomes(a, 1L, None, by=e => [x(e, a.hit.f).first_least()]),
        becomes(a, 2L, None, by=e => [y(e, a.hit.f).first_least()]),
      ]
    })
    let all = of_hit(rules)
    tells(rules.pair(all[0], all[1]))
  }
  inspect(
    [
      judged((_, _) => @m.lit(1L), (_, _) => @m.lit(2L)),
      judged(
        (e, f) => {
          @m.choose(e[f.amount].less(@m.lit(5L)), @m.lit(1L), @m.lit(3L))
        },
        (_, _) => @m.lit(2L),
      ),
      judged((e, f) => e[f.amount], (_, _) => @m.lit(3L)),
    ].join("\n"),
    content=(
      #|other places: one row has caused both
      #|other places: one row has caused both
      #|other places: one row has caused both
    ),
  )
}
