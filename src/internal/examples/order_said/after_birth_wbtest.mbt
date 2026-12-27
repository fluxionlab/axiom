// What a row is born with is what it says when the next layer begins, unless somebody has written into it since: whoever
// has made it, or another who has found it.

///|
/// Two go by a parcel being born: both write what the depot says, and one of them only where `holds`.
fn born_module(
  makes : (Shuts) -> Array[@m.Step[Shuts]],
  holds : (@m.Event[Depot, Parcel]) -> @m.Expr[Depot, Parcel, Bool],
  places~ : (Int32?, Int32?) = (None, None),
) -> @m.Module {
  @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => makes(i))
    w.on(parcel.born(), [
      @m.at(depot, e => @m.by_id(e[parcel.f.depot]), (x, e) => {
        in_its_turn(
          depot_pen,
          places.0,
          @m.when(
            holds(e),
            depot_pen.apply(x.set(depot.f.n, x[depot.f.n] + @m.lit(10L))),
          ).otherwise(@m.skip(why="it is another")),
        )
      }),
      depot_says(_ => @m.lit(2L), place?=places.1),
    ])
  })
}

///|
/// Whose turn it is among those that meet in a parcel.
fn[V] in_parcel_turn(
  place : Int32,
) -> (@m.Cases[Parcel, V]) -> @m.Cases[Parcel, V] {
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
        [f.n.from(@m.lit(0L)), f.state.born(Open)],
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
async test "what a row is born with is not what it says when the next layer begins, where somebody has written into it" {
  let f = parcel.f
  let nothing = (_ : @m.Host[Parcel, Shuts]) => @m.skip(why="it is there")
  let five = (x : @m.Host[Parcel, Shuts]) => {
    parcel_pen.apply(x.set(f.n, @m.lit(5L)))
  }
  let says_five = (e : @m.Event[Depot, Parcel]) => e[f.n].equals(@m.lit(5L))
  let makes : Array[(String, (Shuts) -> Array[@m.Step[Shuts]])] = [
    ("whoever makes it does", i => [finds_or_makes(i, five)]),
    (
      "another does, who finds it",
      i => {
        [
          finds_or_makes(i, nothing, turn=in_parcel_turn(0)),
          then_finds(i, five, turn=in_parcel_turn(1)),
        ]
      },
    ),
  ]
  for one in makes {
    inspect(
      tells_of_the_second_layer(born_module(one.1, says_five)),
      content="say which is first: Depot.n",
    )
    // It says five by then, so the one that asks that writes as well: 2, or 10 and then 2 once more.
    for places in orders {
      ends(
        one.0,
        by_order(
          places, "2 0 | 1 0 open, 7 5 open", "12 0 | 1 0 open, 7 5 open",
        ),
        born_module(one.1, says_five, places~),
        of_depots,
        shuts_one,
      )
    }
  }
}

///|
/// There is no parcel 7 yet: the one that is named has another number.
async fn shuts_one(t : @trial.Trial) -> Unit {
  let at = t.seed(depot, [@trial.holds(depot.f.n, 0L)])
  let one = t.seed(parcel, [
    @trial.holds(parcel.f.depot, at),
    @trial.holds(parcel.f.k, 1L),
    @trial.holds(parcel.f.n, 0L),
    @trial.holds(parcel.f.state, Open),
  ])
  ignore(
    t
    .app()
    .dispatch(shuts, by=t.door().system("c"), [
      shuts.f.one.to(one),
      shuts.f.depot.to(at),
    ]),
  )
}

///|
async test "one that is born and shut in one layer is one to those that go by the one and the other" {
  let f = parcel.f
  let module_ = (places : (Int32?, Int32?)) => {
    @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
      w.when_asked(shuts, (i, _) => {
        [
          finds_or_makes(
            i,
            _ => @m.skip(why="it is there"),
            turn=in_parcel_turn(0),
          ),
          then_finds(
            i,
            x => parcel_pen.apply(x.moves(f.state, from=[Open], to=Shut)),
            turn=in_parcel_turn(1),
          ),
        ]
      })
      w.on(parcel.born(), [says_itself(1L, place?=places.0)])
      w.on(f.state.enters(Shut), [says_itself(2L, place?=places.1)])
    })
  }
  inspect(
    tells_of_the_second_layer(module_((None, None))),
    content="say which is first: Parcel.n",
  )
  for places in orders {
    ends(
      "born and shut",
      by_order(places, "0 0 | 1 0 open, 7 2 shut", "0 0 | 1 0 open, 7 1 shut"),
      module_(places),
      of_depots,
      shuts_one,
    )
  }
}
