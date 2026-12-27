// The kegs and calls are those of in_turn_wbtest.mbt. Who may say which of two goes first is
// told by what they meet in: the owner of that row; of a total, the owner of the row it stands in or of the
// rows that move it. Whatever they meet in has to be put in order by one who may, and all the same way.

///|
struct TwoCalls {
  keg : @m.Field[TwoCalls, @m.Id[Keg], @m.Told]
  slate : @m.Field[TwoCalls, @m.Id[Slate], @m.Found]
}

///|
let two_calls : @m.Interaction[TwoCalls, Unit, @m.System] = @m.interaction(
  "TwoCalls",
  who=@m.system,
  outcome=@m.done(),
  i => {
    keg: i.arg_id("keg_id", keg.name, @m.anyones()),
    slate: i.arg_row(
      "slate_id",
      slate.name,
      missing=no_keg,
      on_its_own="the examples name a slate of that keg",
    ),
  },
)

///|
/// Somebody else's row, at which calls are made: it says of how much the last one was.
struct Slate {
  keg : @m.Field[Slate, @m.Id[Keg], @m.Link]
  last : @m.Field[Slate, Int64, @m.Mutable]
}

///|
let slate_pen : @m.Pen[Slate] = @m.pen(@m.name("Slate"), c => {
  keg: c.refers("keg_id", keg.name),
  last: c.mutable("last", @m.int),
})

///|
let slate : @m.Entity[Slate] = slate_pen.entity()

///|
/// A mark of whoever binds the rules, that has nothing to do with kegs. All marks are numbered.
struct Mark {
  no : @m.Field[Mark, Int64, @m.Stamped]
}

///|
let mark_pen : @m.Pen[Mark] = @m.pen(@m.name("Mark"), c => {
  no: c.sequence("no", within=[]),
})

///|
let mark : @m.Entity[Mark] = mark_pen.entity()

///|
/// Three out of five are called for in one dispatch by each of these two rules. The first always gets them,
/// and the second where there is enough: "not_so_much" where it has found what the first has done, "done"
/// where it has not. Tells how it ended, or that it was refused before.
async fn asked_twice(rules : (TwoCalls) -> Array[@m.Step[TwoCalls]]) -> String {
  let how = asked_twice_in(@app.sqlite(":memory:"), rules)
  @bench.on_postgres("two_owners", async fn(url) {
    assert_eq(asked_twice_in(@app.postgres(url), rules), how)
  })
  how
}

///|
async fn asked_twice_in(
  store : @app.Store,
  rules : (TwoCalls) -> Array[@m.Step[TwoCalls]],
) -> String {
  let module_ = @m.module_(
    "kegs",
    [
      keg.part(),
      gift.part(),
      call.part(),
      ticket.part(),
      slate.part(),
      mark.part(),
      two_calls.part(),
    ],
    wires=w => {
      w.compute(
        keg.f.given,
        @m.sum(gift, by=gift.f.keg, value=x => x[gift.f.n]),
      )
      w.compute(
        keg.f.called,
        @m.sum(call, by=call.f.keg, value=x => x[call.f.n]),
      )
      w.when_asked(two_calls, (i, _) => rules(i))
    },
  )
  let t = @trial.Trial::open([module_], store~, starts_at=start) catch {
    error => return "not opened: \{told_of(error)}"
  }
  let one = t.seed(keg, [
    @trial.holds(keg.f.left, 0L),
    @trial.holds(keg.f.most, 5L),
  ])
  let at = t.seed(slate, [
    @trial.holds(slate.f.keg, one),
    @trial.holds(slate.f.last, 0L),
  ])
  let how = code(async fn() {
    ignore(
      t
      .app()
      .dispatch(two_calls, by=t.door().system("the cellar"), [
        two_calls.f.keg.to(one),
        two_calls.f.slate.to(at),
      ]),
    )
  })
  t.close()
  how
}

///|
type PutInTurn[H] = (@m.Cases[H, TwoCalls]) -> @m.Cases[H, TwoCalls]

///|
/// Both about the keg. What they meet in is how much of it is called for.
async fn of_the_keg(first : PutInTurn[Keg], second : PutInTurn[Keg]) -> String {
  let three = (k : @m.Host[Keg, TwoCalls]) => {
    call_pen.births(_ => [call.f.keg.from(k.id()), call.f.n.from(@m.lit(3))])
  }
  asked_twice(i => {
    let its = (e : @m.Event[Keg, TwoCalls]) => @m.by_id(e[i.keg])
    [
      @m.at(keg, its, (k, _) => first(@m.always(three(k)))),
      @m.at(keg, its, (k, _) => {
        second(
          @m.when(
            (k[keg.f.most] - k[keg.f.called]).at_least(@m.lit(3)),
            three(k),
          ).otherwise(@m.refuse(not_so_much)),
        )
      }),
    ]
  })
}

///|
/// Both about a slate of somebody else. They meet in what it says of the last one, and in how much of the
/// keg is called for.
async fn at_the_slate(
  first : PutInTurn[Slate],
  second : PutInTurn[Slate],
) -> String {
  let calls = (s : @m.Host[Slate, TwoCalls], last : Int64) => {
    slate_pen.apply(s.set(slate.f.last, @m.lit(last)), more=[
      call_pen.born(_ => {
        [call.f.keg.from(s[slate.f.keg]), call.f.n.from(@m.lit(3))]
      }),
    ])
  }
  asked_twice(i => {
    let its = (e : @m.Event[Slate, TwoCalls]) => @m.by_id(e[i.slate])
    let of_keg = slate.f.keg
    [
      @m.at(slate, its, (s, _) => first(@m.always(calls(s, 1L)))),
      @m.at(slate, its, (s, _) => {
        second(
          @m.when(
            (s[of_keg.then(keg.f.most)] - s[of_keg.then(keg.f.called)]).at_least(
              @m.lit(3),
            ),
            calls(s, 2L),
          ).otherwise(@m.refuse(not_so_much)),
        )
      }),
    ]
  })
}

///|
/// The same two about the keg, and each makes a mark besides: so they meet in the numbers of the marks too,
/// for no other reason than that whoever has the marks can say something of them.
async fn with_a_mark(first : PutInTurn[Keg], second : PutInTurn[Keg]) -> String {
  let three = (k : @m.Host[Keg, TwoCalls]) => {
    let calls = call_pen.born(_ => {
      [call.f.keg.from(k.id()), call.f.n.from(@m.lit(3))]
    })
    keg_pen.apply(mark_pen.born(_ => []), more=[calls])
  }
  asked_twice(i => {
    let its = (e : @m.Event[Keg, TwoCalls]) => @m.by_id(e[i.keg])
    [
      @m.at(keg, its, (k, _) => first(@m.always(three(k)))),
      @m.at(keg, its, (k, _) => {
        second(
          @m.when(
            (k[keg.f.most] - k[keg.f.called]).at_least(@m.lit(3)),
            three(k),
          ).otherwise(@m.refuse(not_so_much)),
        )
      }),
    ]
  })
}

///|
/// They meet in nothing: the first writes to the slate and calls for three, and the second only reads both.
/// "not_so_much" where it has found both as the first has left them, "only_one" where one of them, and "done"
/// where it has found them as they were before.
async fn only_read(
  first : PutInTurn[Slate],
  second : PutInTurn[Slate],
) -> String {
  asked_twice(i => {
    let its = (e : @m.Event[Slate, TwoCalls]) => @m.by_id(e[i.slate])
    let called = slate.f.keg.then(keg.f.called)
    [
      @m.at(slate, its, (s, _) => {
        first(
          @m.always(
            slate_pen.apply(s.set(slate.f.last, @m.lit(1)), more=[
              call_pen.born(_ => {
                [call.f.keg.from(s[slate.f.keg]), call.f.n.from(@m.lit(3))]
              }),
            ]),
          ),
        )
      }),
      @m.at(slate, its, (s, _) => {
        let written = s[slate.f.last].equals(@m.lit(1))
        let moved = s[called].equals(@m.lit(3))
        second(
          @m.when(written & moved, @m.refuse(not_so_much))
          .when(written | moved, @m.refuse(only_one))
          .otherwise(@m.skip(why="nothing has come before it")),
        )
      }),
    ]
  })
}

///|
let only_one : @m.Refusal = @m.refusal("only_one")

///|
fn[E, H] at_place(pen : @m.Pen[E], place : Int32) -> PutInTurn[H] {
  cases => pen.in_turn(cases, place~)
}

///|
/// It was told that an order is missing, or that those given go against each other. An application that is
/// refused for any other reason is none of these.
fn unordered(how : String) -> Bool {
  how.has_prefix("not opened: ") && how.contains("C73.who_is_first")
}

///|
async test "whoever owns the total can say who goes first, and whoever owns what moves it can" {
  assert_eq(
    of_the_keg(at_place(keg_pen, 1), at_place(keg_pen, 2)),
    "not_so_much",
  )
  assert_eq(of_the_keg(at_place(keg_pen, 2), at_place(keg_pen, 1)), "done")
  assert_eq(
    of_the_keg(at_place(call_pen, 1), at_place(call_pen, 2)),
    "not_so_much",
  )
}

///|
async test "the places two pens have given are not compared" {
  let how = of_the_keg(at_place(keg_pen, 1), at_place(call_pen, 2))
  assert_true(unordered(how), msg=how)
}

///|
async test "the pen of what they do not meet in says nothing of them" {
  let how = of_the_keg(at_place(ticket_pen, 1), at_place(ticket_pen, 2))
  assert_true(unordered(how), msg=how)
}

///|
async test "a turn from another pen besides does not take away the one both have" {
  let how = of_the_keg(at_place(keg_pen, 1), cases => {
    ticket_pen.in_turn(keg_pen.in_turn(cases, place=2))
  })
  assert_eq(how, "not_so_much")
}

///|
async test "two pens that say the opposite have given no order" {
  let how = of_the_keg(
    cases => call_pen.in_turn(place=2, keg_pen.in_turn(cases, place=1)),
    cases => call_pen.in_turn(place=1, keg_pen.in_turn(cases, place=2)),
  )
  assert_true(unordered(how), msg=how)
}

///|
async test "of two that meet in two things each has to be put in order, and both the same way" {
  let how = at_the_slate(at_place(slate_pen, 1), at_place(slate_pen, 2))
  assert_true(unordered(how), msg="only the slate: \{how}")
  let how = at_the_slate(at_place(keg_pen, 1), at_place(keg_pen, 2))
  assert_true(unordered(how), msg="only the keg: \{how}")
  let both = (at_slate : Int32, of_keg : Int32) => {
    (cases : @m.Cases[Slate, TwoCalls]) => {
      slate_pen.in_turn(place=at_slate, keg_pen.in_turn(cases, place=of_keg))
    }
  }
  assert_eq(at_the_slate(both(1, 1), both(2, 2)), "not_so_much")
  let how = at_the_slate(both(1, 2), both(2, 1))
  assert_true(unordered(how), msg="one this way and one that: \{how}")
}

///|
async test "to meet in a row of one's own as well says nothing of the rows of others" {
  let how = with_a_mark(at_place(mark_pen, 1), at_place(mark_pen, 2))
  assert_true(unordered(how), msg=how)
  let both = (place : Int32) => {
    (cases : @m.Cases[Keg, TwoCalls]) => {
      mark_pen.in_turn(place~, keg_pen.in_turn(cases, place~))
    }
  }
  assert_eq(with_a_mark(both(1), both(2)), "not_so_much")
}

///|
async test "of two that meet in nothing, one order of whoever owns a thing that is read is enough" {
  // Whether it is what was there before or what there is now is for the one that reads to say, and to put it
  // after the other is to say it: of all that it reads.
  assert_eq(
    only_read(at_place(slate_pen, 1), at_place(slate_pen, 2)),
    "not_so_much",
  )
  assert_eq(
    only_read(at_place(keg_pen, 1), at_place(keg_pen, 2)),
    "not_so_much",
  )
  assert_eq(only_read(at_place(slate_pen, 2), at_place(slate_pen, 1)), "done")
  // Somebody has to say it, and whoever owns nothing of what is read has said nothing.
  let how = only_read(cases => cases, cases => cases)
  assert_true(unordered(how), msg=how)
  let how = only_read(at_place(ticket_pen, 1), at_place(ticket_pen, 2))
  assert_true(unordered(how), msg=how)
}

///|
async test "two rules that one row sets off are given different places, which is told before it is opened" {
  // Neither what they were given nor what caused them tells them apart, whatever comes in.
  let how = of_the_keg(at_place(keg_pen, 1), at_place(keg_pen, 1))
  assert_true(how.has_prefix("not opened: "), msg=how)
}
