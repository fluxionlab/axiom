// A value that is one or the other, by a condition of which it is not known whether it holds: it is another than what
// both of them are not.

///|
/// Two rules of one request, each of which makes sure of the kiosk with its own number.
fn by_numbers(
  one : (@m.Event[Kiosk, Moves_in]) -> @m.Expr[Kiosk, Moves_in, Int64],
  other : (@m.Event[Kiosk, Moves_in]) -> @m.Expr[Kiosk, Moves_in, Int64],
) -> String raise {
  let f = kiosk.f
  let sure = (
    k : (@m.Event[Kiosk, Moves_in]) -> @m.Expr[Kiosk, Moves_in, Int64],
    n : Int64,
  ) => {
    @m.at(
      kiosk,
      (e : @m.Event[Kiosk, Moves_in]) => {
        kiosk_pen.or_born(
          [f.depot.matches(e[moves_in.f.depot]), f.k.matches(k(e))],
          [f.m.from(k(e)), f.n.from(@m.lit(n)), f.st.born(In)],
        )
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    )
  }
  let m = @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (_, _) => [sure(one, 1L), sure(other, 2L)])
  })
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("MovesIn")) is Some(rules) &&
    rules.layers() is [[i, j], ..] else {
    fail("no two rules of the request")
  }
  tells(rules.pair(i, j))
}

///|
test "a number that is one of two is none of the others" {
  let i = moves_in.f
  let is_big = (e : @m.Event[Kiosk, Moves_in]) => e[i.k].at_least(@m.lit(9L))
  let one_of = (a : Int64, b : Int64) => {
    (e : @m.Event[Kiosk, Moves_in]) => {
      @m.choose(is_big(e), @m.lit(a), @m.lit(b))
    }
  }
  let is_ = (n : Int64) => (_ : @m.Event[Kiosk, Moves_in]) => @m.lit(n)
  let nested = (e : @m.Event[Kiosk, Moves_in]) => {
    @m.choose(e[i.k].less(@m.lit(2L)), one_of(1L, 2L)(e), @m.lit(3L))
  }
  inspect(
    [
      // Whichever it is, it is another one.
      by_numbers(one_of(1L, 2L), is_(3L)),
      by_numbers(is_(3L), one_of(1L, 2L)),
      by_numbers(one_of(1L, 1L), is_(2L)),
      by_numbers(one_of(1L, 2L), one_of(3L, 4L)),
      by_numbers(nested, is_(4L)),
      // It may be that one.
      by_numbers(one_of(1L, 2L), is_(2L)),
      by_numbers(one_of(1L, 1L), is_(1L)),
      by_numbers(one_of(1L, 2L), one_of(3L, 2L)),
      by_numbers(nested, is_(2L)),
      by_numbers(one_of(1L, 2L), e => e[i.k]),
    ].join("\n"),
    content=(
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
    ),
  )
}

///|
priv struct Hires {
  one : @m.Field[Hires, @m.Id[Dancer], @m.Told]
  depot : @m.Field[Hires, @m.Id[Depot], @m.Found]
}

///|
let hires : @m.Interaction[Hires, Unit, @m.System] = @m.interaction(
  "Hires",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_id("one_id", dancer_row.name, @m.anyones()),
    depot: i.arg_row(
      "depot",
      depot.name,
      missing=no_kiosk,
      on_its_own="for this example",
    ),
  },
)

///|
test "a number that is the same either way is known, whatever it is asked by" {
  let f = kiosk.f
  let judged = (a : Int64, b : Int64) => {
    let sure = (
      k : (@m.Event[Kiosk, Hires]) -> @m.Expr[Kiosk, Hires, Int64],
      n : Int64,
    ) => {
      @m.at(
        kiosk,
        (e : @m.Event[Kiosk, Hires]) => {
          kiosk_pen.or_born(
            [f.depot.matches(e[hires.f.depot]), f.k.matches(k(e))],
            [f.m.from(@m.lit(n)), f.n.from(@m.lit(n)), f.st.born(In)],
          )
        },
        (_, _) => @m.always(@m.skip(why="there is one")),
      )
    }
    let m = @m.module_(
      "kiosks",
      [
        depot.part(),
        kiosk.part(),
        troupe.part(),
        dancer_row.part(),
        hires.part(),
      ],
      wires=w => {
        w.compute(troupe.f.fit, @m.count(dancer_row, by=dancer_row.f.troupe))
        w.when_asked(hires, (_, _) => {
          [
            // Whether somebody still counts is told by his row as it is when the turn comes.
            sure(
              e => {
                @m.choose(dancer.is_live(e[hires.f.one]), @m.lit(a), @m.lit(b))
              },
              1L,
            ),
            sure(_ => @m.lit(3L), 2L),
          ]
        })
      },
    )
    let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
    guard all.iter().find_first(r => r.root().contains("Hires")) is Some(rules) &&
      rules.layers() is [[i, j], ..] else {
      fail("no two rules of the request")
    }
    tells(rules.pair(i, j))
  }
  inspect(
    [judged(1L, 1L), judged(3L, 3L), judged(1L, 2L)].join("\n"),
    content=(
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
      #|say which is first: which Kiosk there are
    ),
  )
}
