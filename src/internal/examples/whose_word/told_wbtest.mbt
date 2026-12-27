// The listing of an application names what is said of who comes first and nothing goes by, and what is written over.

///|
/// What these rules are told of in the two sections about it, or that nothing is.
fn told_of(rules : (Go) -> Array[@m.Step[Go]]) -> String {
  let entities = [
    bar.part(),
    guest.part(),
    pint.part(),
    round.part(),
    stool.part(),
    lamp.part(),
  ]
  let listing = @app.listing([
    @m.module_("bars", [..entities, go.part()], wires=w => {
      w.compute(
        bar.f.drunk,
        @m.sum(pint, by=pint.f.bar, value=x => x[pint.f.n]),
      )
      w.compute(
        bar.f.counted,
        @m.count(guest, by=guest.f.bar, where_=g => guests.is_live(g.id())),
      )
      w.when_asked(go, (i, _) => rules(i))
    }),
  ])
  let out = []
  let mut within = false
  for line in listing.split("\n") {
    if line.has_prefix("== ") {
      within = line == "== said of who is first, and decides nothing"
    }
    if within || line.contains(" in between is lost, ") {
      out.push(line.to_owned())
    }
  }
  if out is [] {
    "nothing"
  } else {
    out.join("\n")
  }
}

///|
/// Sets the number of the bar.
fn sets(i : Go, turns : Turns, n : Int64, over? : @m.Over) -> @m.Step[Go] {
  at_bar(i, turns, (b, _) => {
    @m.always(bar_pen.apply(b.set(bar.f.n, @m.lit(n), over?)))
  })
}

///|
fn sees(i : Go, through : @m.Through[Pint]) -> @m.Step[Go] {
  @m.each(
    pint,
    within=pint.f.bar,
    of=e => e[i.bar],
    missing=gone,
    where_=(_, _) => @m.lit(true),
    through~,
    (p, _) => @m.always(pint_pen.apply(p.set(pint.f.seen, @m.lit(1L)))),
  )
}

///|
test "a turn that decides something is not named, and one that decides nothing is" {
  // Both of these are needed.
  inspect(
    told_of(i => [sets(i, [(OfBar, 1)], 1L), sets(i, [(OfBar, 2)], 2L)]),
    content=(
      #|nothing
    ),
  )
  // Whoever has nothing to do with it has spoken as well.
  inspect(
    told_of(i => {
      [
        sets(i, [(OfBar, 1), (OfLamp, 1)], 1L),
        sets(i, [(OfBar, 2), (OfLamp, 2)], 2L),
      ]
    }),
    content=(
      #|== said of who is first, and decides nothing
      #|Go#1: its turn from the pen of Lamp decides nothing, for that pen has no say in what it meets others in
      #|Go#2: its turn from the pen of Lamp decides nothing, for that pen has no say in what it meets others in
    ),
  )
  // One alone, which meets nobody.
  inspect(
    told_of(i => [sets(i, [(OfBar, 1)], 1L)]),
    content=(
      #|== said of who is first, and decides nothing
      #|Go#1: its turn from the pen of Bar decides nothing, for it meets nothing that has one from that pen
    ),
  )
}

///|
test "an order of rows that decides nothing is named" {
  inspect(
    told_of(i => [sees(i, @m.any_order(why="each by itself"))]),
    content=(
      #|nothing
    ),
  )
  inspect(
    told_of(i => [sees(i, pint_pen.rows_in_turn(by=[pint.f.n.rising()]))]),
    content=(
      #|== said of who is first, and decides nothing
      #|Go#1: the order of its rows that is given by the pen of Pint decides nothing, for what is done for one of them has no bearing on another
    ),
  )
}

///|
test "what is written over is named, with the reason or that there is none" {
  inspect(
    told_of(i => [sets(i, [], 1L, over=@m.over_what_came_between())]),
    content=(
      #|Go#1: what others have made of Bar.n in between is lost, and NO REASON is given
    ),
  )
  inspect(
    told_of(i => {
      [
        sets(
          i,
          [],
          1L,
          over=@m.over_what_came_between(why="the last one counts"),
        ),
      ]
    }),
    content=(
      #|Go#1: what others have made of Bar.n in between is lost, because "the last one counts"
    ),
  )
}
