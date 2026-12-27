// What a row is born with is what it says when the next layer begins, unless somebody has written into it since: whoever
// has made it, or another who has found it.

///|
/// What is said of two that go by a parcel being born: both write what the depot says, and one of them only where
/// `holds`.
fn when_born(
  makes : (Shuts) -> Array[@m.Step[Shuts]],
  holds : (@m.Event[Depot, Parcel]) -> @m.Expr[Depot, Parcel, Bool],
) -> String raise {
  let m = @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => makes(i))
    w.on(parcel.born(), [
      @m.at(depot, e => @m.by_id(e[parcel.f.depot]), (x, e) => {
        @m.when(holds(e), depot_pen.apply(x.set(depot.f.n, @m.lit(1L)))).otherwise(
          @m.skip(why="it is another"),
        )
      }),
      depot_says(_ => @m.lit(2L)),
    ])
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("Shuts")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  tells(rules.pair(i, j))
}

///|
/// Whose turn it is among those that meet in a parcel.
fn[V] at_place(place : Int32) -> (@m.Cases[Parcel, V]) -> @m.Cases[Parcel, V] {
  cases => parcel_pen.in_turn(place~, cases)
}

///|
/// Takes the parcel with the number 7, or makes one that says 0; then `does`.
fn finds_or_makes(
  i : Shuts,
  does : (@m.Host[Parcel, Shuts]) -> @m.Then[Parcel, Shuts],
  turn~ : (@m.Cases[Parcel, Shuts]) -> @m.Cases[Parcel, Shuts] = cases => cases,
) -> @m.Step[Shuts] {
  let f = parcel.f
  @m.at(
    parcel,
    e => {
      parcel_pen.or_born(
        [f.depot.matches(e[i.one.then(f.depot)]), f.k.matches(@m.lit(7L))],
        [f.n.from(@m.lit(0L))],
      )
    },
    (x, _) => turn(@m.always(does(x))),
  )
}

///|
/// Finds the parcel with the number 7.
fn then_finds(
  i : Shuts,
  does : (@m.Host[Parcel, Shuts]) -> @m.Then[Parcel, Shuts],
  turn~ : (@m.Cases[Parcel, Shuts]) -> @m.Cases[Parcel, Shuts] = cases => cases,
) -> @m.Step[Shuts] {
  let f = parcel.f
  @m.at(
    parcel,
    e => {
      @m.by_key(
        [f.depot.matches(e[i.one.then(f.depot)]), f.k.matches(@m.lit(7L))],
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => turn(@m.always(does(x))),
  )
}

///|
test "what a row is born with is not what it says when the next layer begins, where somebody has written into it" {
  let f = parcel.f
  let nothing = (_ : @m.Host[Parcel, Shuts]) => @m.skip(why="it is there")
  let five = (x : @m.Host[Parcel, Shuts]) => {
    parcel_pen.apply(x.set(f.n, @m.lit(5L)))
  }
  let says_five = (e : @m.Event[Depot, Parcel]) => e[f.n].equals(@m.lit(5L))
  // Whoever makes it does.
  inspect(
    when_born(i => [finds_or_makes(i, five)], says_five),
    content="say which is first",
  )
  // Another does, who finds it.
  inspect(
    when_born(
      i => {
        [
          finds_or_makes(i, nothing, turn=at_place(0)),
          then_finds(i, five, turn=at_place(1)),
        ]
      },
      says_five,
    ),
    content="say which is first",
  )
}

///|
test "one that is born and shut in one layer is one to those that go by the one and the other" {
  let own = (n : Int64) => {
    @m.at(parcel, e => @m.by_id(e.id()), (x, _ : OnShut) => {
      @m.always(parcel_pen.apply(x.set(parcel.f.n, @m.lit(n))))
    })
  }
  let f = parcel.f
  let m = @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => {
      [
        finds_or_makes(i, _ => @m.skip(why="it is there"), turn=at_place(0)),
        then_finds(
          i,
          x => parcel_pen.apply(x.moves(f.state, from=[Open], to=Shut)),
          turn=at_place(1),
        ),
      ]
    })
    w.on(parcel.born(), [own(1L)])
    w.on(f.state.enters(Shut), [own(2L)])
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("Shuts")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  inspect(tells(rules.pair(i, j)), content="say which is first")
}
